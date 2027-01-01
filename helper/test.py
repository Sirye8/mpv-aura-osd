"""Shares made-up files on this computer and reads them through the helper: speed, jumps, the limit on memory, and that
every byte is right. `python test.py <folder with the built programs>`"""
import json
import os
import random
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

MB = 1 << 20
where = Path(sys.argv[1]).resolve()
exe = ".exe" if os.name == "nt" else ""
bad = []


def check(what, ok, more=""):
    print("ok  " if ok else "BAD ", what, more, flush=True)
    if not ok:
        bad.append(what)


with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    show = tmp / "show"
    (show / "Subs").mkdir(parents=True)
    data = {"E01.mkv": random.randbytes(150 * MB + 12345), "E02.mkv": random.randbytes(20 * MB + 77), "Subs/E01.srt": b"1\n"}
    for name, b in data.items():
        (show / name).write_bytes(b)
    # It hangs up after 5 quiet seconds, which the helper has to get over.
    seed = subprocess.Popen([where / "examples" / f"seed{exe}", show, tmp / "show.torrent", "30720", "5"], stdout=subprocess.PIPE, text=True)
    # Someone who has nothing yet, and can get it only from the helper.
    (tmp / "empty").mkdir()
    first = seed.stdout.readline().strip()
    taker = subprocess.Popen([where / "examples" / f"seed{exe}", tmp / "empty", tmp / "show.torrent", "0"], stdout=subprocess.PIPE, text=True)
    env = {**os.environ, "MPV_AURA_OSD_PEERS": first + "," + taker.stdout.readline().strip()}
    status = tmp / "status.json"

    def read():
        for _ in range(500):
            try:
                return json.loads(status.read_text())
            except (OSError, ValueError):
                time.sleep(0.02)
        raise SystemExit("the helper says nothing")

    t = time.time()
    parent = subprocess.Popen([sys.executable, "-c", "input()"], stdin=subprocess.PIPE)
    helper = subprocess.Popen([where / f"mpv-aura-osd-torrent{exe}", "--status", status, "--memory", "64", "--upload", "32", "--parent", str(parent.pid)], env=env)
    try:
        said = read()
        base = f"http://127.0.0.1:{said['port']}/{said['word']}/"

        def post(path, body=""):
            return json.load(urllib.request.urlopen(urllib.request.Request(base + path, data=body.encode(), method="POST"), timeout=100))

        def get(name, at, n):
            r = urllib.request.Request(f"{base}{t1['id']}/{files[name]}/x", headers={"Range": f"bytes={at}-"})
            began = time.time()
            with urllib.request.urlopen(r, timeout=40) as r:
                first = r.read(1)
                soon = time.time() - began
                return first + r.read(n - 1) == data[name][at : at + n], soon

        t1 = post("add", str(tmp / "show.torrent"))
        files = {f["path"]: i for i, f in enumerate(t1["files"])}
        check("added", set(files) == set(data), f"{time.time() - t:.2f} s")
        big = len(data["E01.mkv"])
        for what, at, n in [("start", 0, 20 * MB), ("end", big - 1000, 1000), ("ahead", 90 * MB + 5, 30 * MB), ("back, where it was dropped", 3, 20 * MB)]:
            ok, soon = get("E01.mkv", at, n)
            check(what, ok and soon < 5, f"{soon:.2f} s")
        check("a small file", get("Subs/E01.srt", 0, 2)[0])
        for i in range(5):
            at = random.randrange(big - 3 * MB)
            check("somewhere", get("E01.mkv", at, 2 * MB)[0])
        most = 0
        with urllib.request.urlopen(f"{base}{t1['id']}/{files['E01.mkv']}/x", timeout=40) as r:
            at, right = 0, True
            while b := r.read(MB):
                right &= b == data["E01.mkv"][at : at + len(b)]
                at += len(b)
                most = max(most, read()["memory"])
        check("all of it", right and at == big)
        check("never much over its memory", most <= 72 * MB, f"{most // MB} MB")
        post(f"warm/{t1['id']}/{files['E02.mkv']}")
        time.sleep(13)
        ok, soon = get("E02.mkv", 0, MB)
        check("the next one was ready", ok and soon < 0.5, f"{soon:.2f} s")
        sent = read()["torrents"][0]["sent"]
        check("gives back, but not more than it may", 0 < sent <= 32 * 1024 * (time.time() - t) + 64 * 1024, f"{sent / 1024 / (time.time() - t):.0f} KB/s")
        post(f"drop/{t1['id']}")
        time.sleep(0.5)
        post("set", "memory 128\nupload 64")
        t1 = post("add", str(tmp / "show.torrent"))
        time.sleep(12)
        ok, soon = get("E01.mkv", 60 * MB, MB)
        check("after a long silence", ok and soon < 3, f"{soon:.2f} s")
        check("no torrent at all is an answer", "error" in post("add", str(show / "Subs/E01.srt")))
        for path in (f"http://127.0.0.1:{said['port']}/wrong/0/0", f"{base}9/9/x"):
            try:
                urllib.request.urlopen(path)
                check("keeps others out", False)
            except urllib.error.HTTPError as e:
                check("keeps others out", e.code == 404)
        parent.communicate(b"\n")
        check("ends with the player", helper.wait(8) == 0 and not status.exists())
    finally:
        for p in (helper, seed, taker, parent):
            p.kill()
            p.wait()
        seed.stdout.close()
        taker.stdout.close()
if bad:
    raise SystemExit(f"{len(bad)} things are wrong")
