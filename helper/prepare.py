"""Get the source of librqbit from crates.io, check it, and apply librqbit.patch. Run this once before `cargo build`."""
import glob
import hashlib
import io
import os
import shutil
import subprocess
import tarfile
import urllib.request
from pathlib import Path

VERSION = "9.1.0"
SHA256 = "4e35a06e481e854f69141928d067406397b3ad7a47bfdc095bc31325f44f5d13"
HERE = Path(__file__).resolve().parent
OUT = HERE / "librqbit"

kept = glob.glob(os.path.expanduser(f"~/.cargo/registry/cache/*/librqbit-{VERSION}.crate"))
if kept:
    data = Path(kept[0]).read_bytes()
else:
    with urllib.request.urlopen(f"https://static.crates.io/crates/librqbit/librqbit-{VERSION}.crate") as r:
        data = r.read()
if hashlib.sha256(data).hexdigest() != SHA256:
    raise SystemExit("librqbit is not what it should be")
if OUT.exists():
    shutil.rmtree(OUT)
with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as t:
    t.extractall(HERE, filter="data")
(HERE / f"librqbit-{VERSION}").rename(OUT)
# Without this, git looks for the files from the top of the repository.
subprocess.run(["git", "apply", "--unsafe-paths", f"--directory={OUT.relative_to(HERE.parent).as_posix()}", str(HERE / "librqbit.patch")], check=True, cwd=HERE.parent)
print("librqbit is ready")
