//! Plays torrents for mpv-aura-osd. mpv starts this while a torrent is open and it ends with it. It answers only to this
//! computer, and only to those who know the word in the address, which is another one each time.
//!
//!   POST /<word>/add                   a magnet link, an address or the path of a .torrent file; answers with its files
//!   GET  /<word>/<torrent>/<file>/...  a file, or a part of it
//!   POST /<word>/warm/<torrent>/<file> begins to fetch the start of a file
//!   POST /<word>/drop/<torrent>        forgets a torrent
//!   POST /<word>/set                   lines with `memory <MB>` and `upload <KB/s>`
//!   POST /<word>/quit
//!
//! What happens is written into a small file for mpv once a second: reading that costs nothing.
#![cfg_attr(windows, windows_subsystem = "windows")]

mod store;

use std::{
    collections::HashMap,
    io::SeekFrom,
    num::NonZeroU32,
    path::PathBuf,
    sync::{Arc, Mutex, atomic::Ordering},
    time::{Duration, Instant},
};

use anyhow::{Context, bail};
use librqbit::{
    AddTorrent, AddTorrentOptions, ConnectionOptions, DhtSessionConfig, FileStream, ManagedTorrent, PeerConnectionOptions, STREAM_WINDOW, Session, SessionOptions,
    limits::LimitsConfig,
};
use serde_json::json;
use store::{Hash, Store};
use tokio::{
    io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt},
    net::{TcpListener, TcpStream},
};

const MB: u64 = 1024 * 1024;

struct Args {
    status: PathBuf,
    memory: u64,
    upload: u32,
    parent: Option<u32>,
}

fn args() -> anyhow::Result<Args> {
    let mut a = Args { status: PathBuf::new(), memory: 128, upload: 32, parent: None };
    let mut list = std::env::args().skip(1);
    while let Some(name) = list.next() {
        if name == "--version" {
            println!("{}", env!("CARGO_PKG_VERSION"));
            std::process::exit(0);
        }
        let v = list.next().with_context(|| format!("{name} needs a value"))?;
        match name.as_str() {
            "--status" => a.status = v.into(),
            "--memory" => a.memory = v.parse()?,
            "--upload" => a.upload = v.parse()?,
            "--parent" => a.parent = Some(v.parse()?),
            _ => bail!("{name} is not known"),
        }
    }
    if a.status.as_os_str().is_empty() {
        bail!("mpv-aura-osd starts this by itself when a torrent is opened");
    }
    Ok(a)
}

struct Torrent {
    handle: Arc<ManagedTorrent>,
    hash: Hash,
    /// Stands at the end of a file and wants nothing. Without any reader the library would hang up on everyone.
    _parked: FileStream,
    warm: Option<Warm>,
    down: (Instant, u64, f64),
    up: (u64, f64),
}

/// The start of the next episode and its last bytes, where the table of contents of many files is.
struct Warm {
    file: usize,
    _streams: [FileStream; 2],
    _held: [Held; 2],
}

/// A part that has to stay, for as long as this lives.
struct Held(Arc<Store>, u64);
impl Held {
    fn new(store: &Arc<Store>, hash: Hash) -> Self {
        Self(store.clone(), store.reader(hash))
    }
    fn keep(&self, from: u64, to: u64) {
        self.0.reads(self.1, from, to);
    }
}
impl Drop for Held {
    fn drop(&mut self) {
        self.0.leaves(self.1);
    }
}

struct App {
    word: String,
    session: Arc<Session>,
    store: Arc<Store>,
    torrents: Mutex<HashMap<usize, Torrent>>,
    /// Where the last one who reads is: torrent, file, place in it.
    reading: Mutex<Option<(usize, usize, u64)>>,
    quit: tokio::sync::Notify,
    start: Instant,
}

impl App {
    /// The more who read at once, the less far ahead for each.
    fn share(&self) -> u64 {
        let n = self.store.readers().max(1);
        let window = (self.store.limit.load(Ordering::Relaxed) * 3 / 4 / n).clamp(4 * MB, 256 * MB);
        STREAM_WINDOW.store(window, Ordering::Relaxed);
        window
    }

    async fn add(&self, body: &str) -> anyhow::Result<serde_json::Value> {
        let what = body.trim();
        if what.is_empty() {
            bail!("nothing to open");
        }
        // For tests: someone who is known already.
        let peers: Vec<_> = std::env::var("MPV_AURA_OSD_PEERS").unwrap_or_default().split(',').filter_map(|p| p.parse().ok()).collect();
        let add = if what.starts_with("magnet:") || what.starts_with("http://") || what.starts_with("https://") {
            AddTorrent::from_url(what)
        } else {
            AddTorrent::from_bytes(tokio::fs::read(what).await.context("the file could not be read")?)
        };
        let options = AddTorrentOptions {
            only_files: Some(vec![]),
            overwrite: true,
            initial_peers: (!peers.is_empty()).then_some(peers),
            ..Default::default()
        };
        let handle = tokio::time::timeout(Duration::from_secs(90), self.session.add_torrent(add, Some(options)))
            .await
            .ok()
            .context("nobody who has it answered")??
            .into_handle()
            .context("not added")?;
        handle.wait_until_initialized().await?;
        let id = handle.id();
        let files: Vec<(String, u64)> = handle.with_metadata(|m| {
            m.file_infos.iter().map(|f| (f.relative_filename.to_string_lossy().replace('\\', "/"), f.len)).collect()
        })?;
        let known = self.torrents.lock().unwrap().contains_key(&id);
        if !known {
            let largest = files.iter().enumerate().max_by_key(|(_, f)| f.1).context("it is empty")?.0;
            let mut parked = handle.clone().stream(largest).await?;
            parked.seek(SeekFrom::End(0)).await?;
            self.torrents.lock().unwrap().insert(id, Torrent {
                hash: handle.info_hash().0,
                handle: handle.clone(),
                _parked: parked,
                warm: None,
                down: (Instant::now(), 0, 0.0),
                up: (0, 0.0),
            });
        }
        Ok(json!({
            "id": id, "name": handle.name(), "hash": handle.info_hash().as_string(),
            "files": files.iter().map(|(path, size)| json!({"path": path, "size": size})).collect::<Vec<_>>(),
        }))
    }

    fn torrent(&self, id: usize) -> anyhow::Result<(Arc<ManagedTorrent>, Hash)> {
        let g = self.torrents.lock().unwrap();
        let t = g.get(&id).context("no such torrent")?;
        Ok((t.handle.clone(), t.hash))
    }

    /// The next episode: its start is there before anyone asks.
    async fn warm(&self, id: usize, file: usize) -> anyhow::Result<()> {
        let (handle, hash) = self.torrent(id)?;
        let (start, len) = handle
            .with_metadata(|m| m.file_infos.get(file).map(|f| (f.offset_in_torrent, f.len)))?
            .context("no such file")?;
        let tail = len.saturating_sub(MB);
        let held = [Held::new(&self.store, hash), Held::new(&self.store, hash)];
        held[0].keep(start, start + self.share().min(len));
        held[1].keep(start + tail, start + len);
        let first = handle.clone().stream(file).await?;
        let mut last = handle.stream(file).await?;
        last.seek(SeekFrom::Start(tail)).await?;
        if let Some(t) = self.torrents.lock().unwrap().get_mut(&id) {
            t.warm = Some(Warm { file, _streams: [first, last], _held: held });
        }
        Ok(())
    }

    fn set(&self, body: &str) {
        for line in body.lines() {
            match line.split_once(' ').map(|(k, v)| (k, v.trim().parse::<u32>())) {
                Some(("memory", Ok(v))) => self.store.limit.store(v.max(32) as u64 * MB, Ordering::Relaxed),
                // None at all can only be chosen at the start.
                Some(("upload", Ok(v))) if v > 0 => {
                    self.session.ratelimits.set_upload_bps(NonZeroU32::new(v.max(16).saturating_mul(1024)))
                }
                _ => {}
            }
        }
    }

    async fn forget(&self, id: usize) -> anyhow::Result<()> {
        let t = self.torrents.lock().unwrap().remove(&id);
        if let Some(t) = t {
            self.session.delete(id.into(), false).await?;
            self.store.drop_torrent(t.hash);
        }
        Ok(())
    }

    /// Lets go of what is over the limit.
    fn tidy(&self) {
        for (hash, pieces) in self.store.surplus() {
            let live = self.torrents.lock().unwrap().values().find(|t| t.hash == hash).and_then(|t| t.handle.live());
            // First the torrent, so that nobody is sent to an empty place.
            if let Some(live) = live {
                if live.forget_pieces(&pieces).is_err() {
                    continue;
                }
            }
            self.store.drop_pieces(hash, &pieces);
        }
    }

    fn status(&self) -> serde_json::Value {
        let reading = *self.reading.lock().unwrap();
        let mut g = self.torrents.lock().unwrap();
        let now = Instant::now();
        let list: Vec<_> = g
            .iter_mut()
            .map(|(id, t)| {
                let stats = t.handle.stats();
                let (mut peers, mut seen) = (0, 0);
                if let Some(l) = &stats.live {
                    if l.snapshot.peer_stats.live == 0
                        && now.duration_since(self.start).as_secs() % 5 == 0
                        && let Some(live) = t.handle.live()
                    {
                        live.call_back();
                    }
                    (peers, seen) = (l.snapshot.peer_stats.live, l.snapshot.peer_stats.seen);
                    let dt = (now - t.down.0).as_secs_f64();
                    if dt > 0.5 {
                        // Calmed down, so that the number can be read.
                        let f = if t.down.2 == 0.0 { 1.0 } else { 0.35 };
                        t.down.2 += ((l.snapshot.fetched_bytes.saturating_sub(t.down.1)) as f64 / dt - t.down.2) * f;
                        t.up.1 += ((l.snapshot.uploaded_bytes.saturating_sub(t.up.0)) as f64 / dt - t.up.1) * f;
                        t.up.0 = l.snapshot.uploaded_bytes;
                        t.down = (now, l.snapshot.fetched_bytes, t.down.2);
                    }
                }
                let mut one = json!({"id": id, "down": t.down.2 as u64, "up": t.up.1 as u64, "peers": peers, "seen": seen, "sent": stats.uploaded_bytes, "error": stats.error});
                if let Some((r, file, at)) = reading
                    && r == *id
                    && let Ok((from, len)) = t.handle.with_metadata(|m| (m.file_infos[file].offset_in_torrent, m.file_infos[file].len))
                {
                    one["file"] = json!(file);
                    one["at"] = json!(at);
                    one["ahead"] = json!(self.store.ahead(t.hash, from + at, from + len));
                }
                one
            })
            .collect();
        json!({"torrents": list, "memory": self.store.bytes(), "limit": self.store.limit.load(Ordering::Relaxed)})
    }

    async fn answer(self: &Arc<Self>, mut s: TcpStream) -> anyhow::Result<()> {
        s.set_nodelay(true)?;
        let mut head = Vec::with_capacity(1024);
        let body_at = loop {
            let n = tokio::time::timeout(Duration::from_secs(10), s.read_buf(&mut head)).await??;
            if let Some(i) = head.windows(4).position(|w| w == b"\r\n\r\n") {
                break i + 4;
            }
            if n == 0 || head.len() > 16384 {
                bail!("no request");
            }
        };
        let text = String::from_utf8_lossy(&head[..body_at]).into_owned();
        let mut lines = text.split("\r\n");
        let mut first = lines.next().unwrap_or("").split(' ');
        let (method, path) = (first.next().unwrap_or(""), first.next().unwrap_or(""));
        let header = |name: &str| {
            text.split("\r\n").skip(1).find_map(|l| {
                let (k, v) = l.split_once(':')?;
                k.eq_ignore_ascii_case(name).then(|| v.trim().to_owned())
            })
        };
        let mut parts = path.split('?').next().unwrap_or("").trim_start_matches('/').split('/');
        if parts.next() != Some(&self.word) {
            return reply(&mut s, "404 Not Found", "{}").await;
        }
        let parts: Vec<&str> = parts.collect();
        if method == "GET" || method == "HEAD" {
            let (Some(Ok(id)), Some(Ok(file))) = (parts.first().map(|p| p.parse()), parts.get(1).map(|p| p.parse())) else {
                return reply(&mut s, "404 Not Found", "{}").await;
            };
            return self.send(s, id, file, method == "HEAD", header("range")).await;
        }
        if method != "POST" {
            return reply(&mut s, "405 Method Not Allowed", "{}").await;
        }
        let want: usize = header("content-length").and_then(|v| v.parse().ok()).unwrap_or(0);
        if want > 65536 {
            return reply(&mut s, "413 Content Too Large", "{}").await;
        }
        while head.len() < body_at + want {
            if tokio::time::timeout(Duration::from_secs(10), s.read_buf(&mut head)).await?? == 0 {
                bail!("half a request");
            }
        }
        let body = String::from_utf8_lossy(&head[body_at..]).into_owned();
        let number = |i: usize| parts.get(i).and_then(|p| p.parse::<usize>().ok()).context("no number");
        let done = match parts.first().copied() {
            Some("add") => self.add(&body).await,
            Some("warm") => self.warm(number(1)?, number(2)?).await.map(|_| json!({})),
            Some("drop") => self.forget(number(1)?).await.map(|_| json!({})),
            Some("set") => {
                self.set(&body);
                Ok(json!({}))
            }
            Some("quit") => {
                reply(&mut s, "200 OK", "{}").await?;
                self.quit.notify_one();
                return Ok(());
            }
            _ => return reply(&mut s, "404 Not Found", "{}").await,
        };
        let text = match done {
            Ok(v) => v,
            Err(e) => json!({"error": format!("{e:#}")}),
        };
        reply(&mut s, "200 OK", &text.to_string()).await
    }

    async fn send(self: &Arc<Self>, mut s: TcpStream, id: usize, file: usize, only_head: bool, range: Option<String>) -> anyhow::Result<()> {
        let found = self.torrent(id).ok().and_then(|(h, hash)| {
            let info = h.with_metadata(|m| m.file_infos.get(file).map(|f| (f.offset_in_torrent, f.len))).ok()??;
            Some((h, hash, info.0, info.1))
        });
        let Some((handle, hash, start, len)) = found else {
            return reply(&mut s, "404 Not Found", "{}").await;
        };
        let (mut from, mut to, mut part) = (0, len, false);
        if let Some(r) = range.as_deref().and_then(|r| r.strip_prefix("bytes=")) {
            let (a, b) = r.split_once('-').unwrap_or((r, ""));
            match (a.trim().parse::<u64>(), b.trim().parse::<u64>()) {
                (Ok(a), b) => (from, to) = (a, b.map(|b| b.saturating_add(1)).unwrap_or(len).min(len)),
                (Err(_), Ok(last)) => from = len.saturating_sub(last),
                _ => {}
            }
            part = true;
            if from >= len || from >= to {
                let h = format!("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{len}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                return Ok(s.write_all(h.as_bytes()).await?);
            }
        }
        let mut h = format!(
            "HTTP/1.1 {}\r\nContent-Type: application/octet-stream\r\nAccept-Ranges: bytes\r\nContent-Length: {}\r\nConnection: close\r\n",
            if part { "206 Partial Content" } else { "200 OK" },
            to - from
        );
        if part {
            h += &format!("Content-Range: bytes {from}-{}/{len}\r\n", to - 1);
        }
        s.write_all((h + "\r\n").as_bytes()).await?;
        if only_head {
            return Ok(());
        }

        let held = Held::new(&self.store, hash);
        let mut window = self.share();
        let at = start + from;
        held.keep(at, at + window);
        let mut stream = handle.clone().stream(file).await?;
        stream.seek(SeekFrom::Start(from)).await?;
        // It has arrived, so nobody has to go ahead any more.
        if let Some(t) = self.torrents.lock().unwrap().get_mut(&id) {
            t.warm.take_if(|w| w.file == file);
        }
        if let Some(live) = handle.live() {
            live.call_back();
        }
        let (mut ear, mut mouth) = s.split();
        let mut buf = vec![0u8; 256 * 1024];
        let (mut noise, mut told) = ([0u8; 64], Instant::now() - Duration::from_secs(9));
        let mut tries = 0;
        while from < to {
            if told.elapsed() > Duration::from_millis(300) {
                told = Instant::now();
                window = self.share();
                *self.reading.lock().unwrap() = Some((id, file, from));
            }
            held.keep((start + from).saturating_sub(4 * MB), start + from + window);
            let want = ((to - from) as usize).min(buf.len());
            let n = tokio::select! {
                n = stream.read(&mut buf[..want]) => n,
                // mpv hangs up when it jumps somewhere else.
                r = ear.read(&mut noise) => match r { Ok(n) if n > 0 => continue, _ => return Ok(()) },
            };
            match n {
                Ok(0) => break,
                Ok(n) => {
                    mouth.write_all(&buf[..n]).await?;
                    from += n as u64;
                    tries = 0;
                }
                // It was dropped in the same moment. It comes again.
                Err(_) if tries < 20 => {
                    tries += 1;
                    tokio::time::sleep(Duration::from_millis(50)).await;
                }
                Err(e) => return Err(e.into()),
            }
        }
        Ok(())
    }
}

async fn reply(s: &mut TcpStream, state: &str, body: &str) -> anyhow::Result<()> {
    let h = format!("HTTP/1.1 {state}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len());
    s.write_all(h.as_bytes()).await?;
    Ok(s.shutdown().await?)
}

#[cfg(windows)]
fn alive(pid: u32) -> bool {
    use windows_sys::Win32::{
        Foundation::{CloseHandle, WAIT_TIMEOUT},
        System::Threading::{OpenProcess, PROCESS_SYNCHRONIZE, WaitForSingleObject},
    };
    unsafe {
        let h = OpenProcess(PROCESS_SYNCHRONIZE, 0, pid);
        if h.is_null() {
            return false;
        }
        let there = WaitForSingleObject(h, 0) == WAIT_TIMEOUT;
        CloseHandle(h);
        there
    }
}
#[cfg(not(windows))]
fn alive(pid: u32) -> bool {
    unsafe { libc::kill(pid as i32, 0) == 0 }
}

/// Random numbers of the system, which a hasher is started with.
fn secret() -> String {
    use std::hash::{BuildHasher, Hasher};
    (0..3).map(|_| format!("{:016x}", std::hash::RandomState::new().build_hasher().finish())).collect()
}

fn write(path: &PathBuf, v: &serde_json::Value) {
    // mpv never sees half of it.
    let new = path.with_extension("new");
    let mut how = std::fs::OpenOptions::new();
    how.write(true).create(true).truncate(true);
    // The word in it is nobody else's business.
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut how, 0o600);
    if how.open(&new).and_then(|mut f| std::io::Write::write_all(&mut f, v.to_string().as_bytes())).is_ok() {
        let _ = std::fs::rename(&new, path);
    }
}

async fn run(a: Args) -> anyhow::Result<()> {
    let store = Store::new(a.memory.max(32) * MB);
    let session = Session::new_with_opts(std::env::temp_dir(), SessionOptions {
        // Nothing about torrents is kept on this computer.
        dht: Some(DhtSessionConfig { persistence: None, ..Default::default() }),
        listen: None,
        // A full buffer makes for quiet connections, and others allow two minutes of that.
        connect: Some(ConnectionOptions {
            peer_opts: Some(PeerConnectionOptions {
                read_write_timeout: Some(Duration::from_secs(150)),
                keep_alive_interval: Some(Duration::from_secs(60)),
                ..Default::default()
            }),
            ..Default::default()
        }),
        default_storage_factory: Some(store.factory()),
        ratelimits: LimitsConfig { upload_bps: NonZeroU32::new(if a.upload > 0 { a.upload.max(16).saturating_mul(1024) } else { 0 }), download_bps: None },
        disable_upload: a.upload == 0,
        runtime_worker_threads: Some(64),
        ..Default::default()
    })
    .await?;
    let listener = TcpListener::bind("127.0.0.1:0").await?;
    let port = listener.local_addr()?.port();
    let app = Arc::new(App {
        word: secret(),
        session,
        store,
        torrents: Default::default(),
        reading: Default::default(),
        quit: Default::default(),
        start: Instant::now(),
    });
    write(&a.status, &json!({"port": port, "word": app.word}));

    let server = app.clone();
    tokio::spawn(async move {
        loop {
            match listener.accept().await {
                Ok((s, _)) => {
                    let app = server.clone();
                    tokio::spawn(async move {
                        let _ = app.answer(s).await;
                    });
                }
                Err(_) => tokio::time::sleep(Duration::from_millis(100)).await,
            }
        }
    });
    let keeper = app.clone();
    tokio::spawn(async move {
        loop {
            keeper.store.changed.notified().await;
            keeper.tidy();
        }
    });

    let mut every = tokio::time::interval(Duration::from_secs(1));
    loop {
        tokio::select! {
            _ = app.quit.notified() => break,
            _ = every.tick() => {
                if a.parent.is_some_and(|p| !alive(p)) {
                    break;
                }
                app.tidy();
                let mut v = app.status();
                v["port"] = json!(port);
                v["word"] = json!(app.word);
                write(&a.status, &v);
            }
        }
    }
    let _ = tokio::time::timeout(Duration::from_secs(2), app.session.stop()).await;
    Ok(())
}

fn main() {
    let a = match args() {
        Ok(a) => a,
        Err(e) => {
            eprintln!("{e:#}");
            std::process::exit(2);
        }
    };
    let status = a.status.clone();
    let done = tokio::runtime::Builder::new_multi_thread().worker_threads(2).enable_all().build().map_err(Into::into).and_then(|r| {
        let out = r.block_on(run(a));
        r.shutdown_timeout(Duration::from_millis(200));
        out
    });
    match done {
        Ok(()) => drop(std::fs::remove_file(&status)),
        Err(e) => write(&status, &json!({"error": format!("{e:#}")})),
    }
}
