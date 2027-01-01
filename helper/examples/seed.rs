//! For tests: shares a folder on this computer. `seed <folder> <torrent file to write> <KB/s, 0 for no limit> [seconds of
//! silence before it hangs up]`, then it prints the address to give to the helper.
use std::{num::NonZeroU32, path::Path, time::Duration};

use librqbit::{AddTorrent, AddTorrentOptions, ConnectionOptions, CreateTorrentOptions, PeerConnectionOptions, ListenerMode, ListenerOptions, Session, SessionOptions, create_torrent, limits::LimitsConfig, spawn_utils::BlockingSpawner};

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let folder = Path::new(&a[0]);
    // With an empty folder it wants what is in the torrent instead.
    let bytes = if std::fs::read_dir(folder)?.next().is_none() {
        std::fs::read(&a[1])?.into()
    } else {
        let options = CreateTorrentOptions { piece_length: Some(1024 * 1024), ..Default::default() };
        let bytes = create_torrent(folder, options, &BlockingSpawner::new(4)).await?.as_bytes()?;
        std::fs::write(&a[1], &bytes)?;
        bytes
    };
    let session = Session::new_with_opts(folder.into(), SessionOptions {
        dht: None,
        connect: Some(ConnectionOptions {
            peer_opts: Some(PeerConnectionOptions { read_write_timeout: Some(Duration::from_secs(a.get(3).map_or(150, |s| s.parse().unwrap()))), ..Default::default() }),
            ..Default::default()
        }),
        listen: Some(ListenerOptions { mode: ListenerMode::TcpOnly, listen_addr: ([127, 0, 0, 1], 0).into(), ipv4_only: true, ..Default::default() }),
        ratelimits: LimitsConfig { upload_bps: NonZeroU32::new(a[2].parse::<u32>()? * 1024), download_bps: None },
        ..Default::default()
    })
    .await?;
    let t = session
        .add_torrent(AddTorrent::from_bytes(bytes), Some(AddTorrentOptions { overwrite: true, output_folder: Some(a[0].clone()), ..Default::default() }))
        .await?
        .into_handle()
        .unwrap();
    t.wait_until_initialized().await?;
    println!("127.0.0.1:{}", session.listen_addr().unwrap().port());
    std::future::pending().await
}
