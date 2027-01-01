//! Where the pieces are: in memory, as many as the limit allows. Nothing is written to disk.
use std::{
    collections::HashMap,
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, Ordering},
    },
    time::{Duration, Instant},
};

use anyhow::{Context, bail};
use librqbit::{
    ManagedTorrentShared, TorrentMetadata,
    storage::{BoxStorageFactory, StorageFactory, StorageFactoryExt, TorrentStorage},
};
use tokio::sync::Notify;

pub type Hash = [u8; 20];

struct Piece {
    data: Vec<u8>,
    done: bool,
    used: Instant,
}

/// Someone who reads, and the part of the torrent that has to stay for them.
struct Reader {
    hash: Hash,
    from: u64,
    to: u64,
}

#[derive(Default)]
struct Inner {
    pieces: HashMap<(Hash, u32), Piece>,
    readers: HashMap<u64, Reader>,
    lengths: HashMap<Hash, u64>,
    bytes: u64,
    next: u64,
}

pub struct Store {
    inner: Mutex<Inner>,
    pub limit: AtomicU64,
    pub changed: Notify,
}

impl Store {
    pub fn new(limit: u64) -> Arc<Self> {
        Arc::new(Self { inner: Default::default(), limit: AtomicU64::new(limit), changed: Notify::new() })
    }

    pub fn factory(self: &Arc<Self>) -> BoxStorageFactory {
        Factory(self.clone()).boxed()
    }

    pub fn bytes(&self) -> u64 {
        self.inner.lock().unwrap().bytes
    }

    pub fn reader(&self, hash: Hash) -> u64 {
        let mut g = self.inner.lock().unwrap();
        g.next += 1;
        let id = g.next;
        g.readers.insert(id, Reader { hash, from: 0, to: 0 });
        id
    }
    pub fn readers(&self) -> u64 {
        self.inner.lock().unwrap().readers.len() as u64
    }
    pub fn reads(&self, id: u64, from: u64, to: u64) {
        if let Some(r) = self.inner.lock().unwrap().readers.get_mut(&id) {
            (r.from, r.to) = (from, to);
        }
    }
    pub fn leaves(&self, id: u64) {
        self.inner.lock().unwrap().readers.remove(&id);
    }

    /// What is there without a gap from a place on.
    pub fn ahead(&self, hash: Hash, from: u64, end: u64) -> u64 {
        let g = self.inner.lock().unwrap();
        let Some(&len) = g.lengths.get(&hash) else { return 0 };
        let mut piece = (from / len) as u32;
        while g.pieces.get(&(hash, piece)).is_some_and(|p| p.done) && piece as u64 * len < end {
            piece += 1;
        }
        (piece as u64 * len).min(end).saturating_sub(from)
    }

    /// What has to go to stay under the limit, the longest unused first. It is only chosen here: the torrent has to
    /// hear about it before the data goes.
    pub fn surplus(&self) -> HashMap<Hash, Vec<u32>> {
        let g = self.inner.lock().unwrap();
        let mut out: HashMap<Hash, Vec<u32>> = HashMap::new();
        let limit = self.limit.load(Ordering::Relaxed);
        let free = |hash: &Hash, piece: u32| {
            let len = g.lengths.get(hash).copied().unwrap_or(1);
            let (a, b) = (piece as u64 * len, (piece as u64 + 1) * len);
            !g.readers.values().any(|r| r.hash == *hash && a < r.to && b > r.from)
        };
        let now = Instant::now();
        // Begun, and then nobody wanted it any more.
        let mut bytes = g.bytes;
        for ((hash, piece), p) in &g.pieces {
            if !p.done && now - p.used > Duration::from_secs(30) && free(hash, *piece) {
                bytes -= p.data.len() as u64;
                out.entry(*hash).or_default().push(*piece);
            }
        }
        if bytes > limit {
            let mut old: Vec<_> = g.pieces.iter().filter(|((h, n), p)| p.done && free(h, *n)).collect();
            old.sort_by_key(|(_, p)| p.used);
            for ((hash, piece), p) in old {
                if bytes <= limit {
                    break;
                }
                bytes -= p.data.len() as u64;
                out.entry(*hash).or_default().push(*piece);
            }
        }
        out
    }
    pub fn drop_pieces(&self, hash: Hash, pieces: &[u32]) {
        drop_all(&mut self.inner.lock().unwrap(), hash, pieces);
    }
    pub fn drop_torrent(&self, hash: Hash) {
        let mut g = self.inner.lock().unwrap();
        let all: Vec<u32> = g.pieces.keys().filter(|k| k.0 == hash).map(|k| k.1).collect();
        drop_all(&mut g, hash, &all);
    }
}

fn drop_all(g: &mut Inner, hash: Hash, pieces: &[u32]) {
    for p in pieces {
        if let Some(p) = g.pieces.remove(&(hash, *p)) {
            g.bytes -= p.data.len() as u64;
        }
    }
}

#[derive(Clone)]
struct Factory(Arc<Store>);

impl StorageFactory for Factory {
    type Storage = Memory;
    fn create(&self, shared: &ManagedTorrentShared, metadata: &TorrentMetadata) -> anyhow::Result<Memory> {
        let lengths = metadata.lengths();
        let hash = shared.info_hash.0;
        let piece = lengths.default_piece_length() as u64;
        self.0.inner.lock().unwrap().lengths.insert(hash, piece);
        Ok(Memory {
            store: self.0.clone(),
            hash,
            piece,
            total: lengths.total_length(),
            files: metadata.file_infos.iter().map(|f| f.offset_in_torrent).collect(),
        })
    }
    fn clone_box(&self) -> BoxStorageFactory {
        self.clone().boxed()
    }
}

#[derive(Clone)]
struct Memory {
    store: Arc<Store>,
    hash: Hash,
    piece: u64,
    total: u64,
    files: Vec<u64>,
}

impl Memory {
    /// The parts of pieces that `len` bytes at a place in a file are made of: piece, place in it, length.
    fn parts(&self, file: usize, offset: u64, len: usize) -> anyhow::Result<Vec<(u32, usize, usize)>> {
        let mut at = self.files.get(file).context("no such file")? + offset;
        let end = at + len as u64;
        if end > self.total {
            bail!("beyond the end");
        }
        let mut out = Vec::with_capacity(2);
        while at < end {
            let within = at % self.piece;
            let n = (self.piece - within).min(end - at);
            out.push(((at / self.piece) as u32, within as usize, n as usize));
            at += n;
        }
        Ok(out)
    }
}

impl TorrentStorage for Memory {
    fn init(&mut self, _: &ManagedTorrentShared, _: &TorrentMetadata) -> anyhow::Result<()> {
        Ok(())
    }

    fn pread_exact(&self, file: usize, offset: u64, buf: &mut [u8]) -> anyhow::Result<()> {
        let mut g = self.store.inner.lock().unwrap();
        let mut done = 0;
        for (piece, from, n) in self.parts(file, offset, buf.len())? {
            let p = g.pieces.get_mut(&(self.hash, piece)).context("not in memory")?;
            p.used = Instant::now();
            buf[done..done + n].copy_from_slice(&p.data[from..from + n]);
            done += n;
        }
        Ok(())
    }

    fn pwrite_all(&self, file: usize, offset: u64, buf: &[u8]) -> anyhow::Result<()> {
        let mut g = self.store.inner.lock().unwrap();
        let g = &mut *g;
        let mut done = 0;
        for (piece, from, n) in self.parts(file, offset, buf.len())? {
            let p = g.pieces.entry((self.hash, piece)).or_insert_with(|| {
                let len = self.piece.min(self.total - piece as u64 * self.piece);
                g.bytes += len;
                Piece { data: vec![0; len as usize], done: false, used: Instant::now() }
            });
            p.used = Instant::now();
            p.data[from..from + n].copy_from_slice(&buf[done..done + n]);
            done += n;
        }
        Ok(())
    }

    fn on_piece_completed(&self, piece: librqbit_core::lengths::ValidPieceIndex) -> anyhow::Result<()> {
        if let Some(p) = self.store.inner.lock().unwrap().pieces.get_mut(&(self.hash, piece.get())) {
            p.done = true;
        }
        self.store.changed.notify_one();
        Ok(())
    }

    fn remove_file(&self, _: usize, _: &Path) -> anyhow::Result<()> {
        Ok(())
    }
    fn remove_directory_if_empty(&self, _: &Path) -> anyhow::Result<()> {
        Ok(())
    }
    fn ensure_file_length(&self, _: usize, _: u64) -> anyhow::Result<()> {
        Ok(())
    }
    fn take(&self) -> anyhow::Result<Box<dyn TorrentStorage>> {
        Ok(Box::new(self.clone()))
    }
}
