"""Collects the licenses of everything that is built into the helper. `python licenses.py <target> <file to write>`"""
import json
import subprocess
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
meta = json.loads(subprocess.run(["cargo", "metadata", "--format-version", "1", "--filter-platform", sys.argv[1]], cwd=here, check=True, capture_output=True).stdout)
nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
packages = {p["id"]: p for p in meta["packages"]}
todo, seen = [meta["resolve"]["root"]], set()
while todo:
    i = todo.pop()
    if i not in seen:
        seen.add(i)
        todo += [d["pkg"] for d in nodes[i]["deps"] if any(k["kind"] != "dev" for k in d["dep_kinds"])]
out, texts = ["mpv-aura-osd-torrent is GPL-3.0-or-later. This is what it is built with.", ""], {}
for p in sorted((packages[i] for i in seen), key=lambda p: p["name"]):
    if p["id"] == meta["resolve"]["root"]:
        continue
    name = f"{p['name']} {p['version']}"
    out.append(f"{name}: {p['license'] or 'see below'}  {p['repository'] or ''}".rstrip())
    for f in sorted(Path(p["manifest_path"]).parent.iterdir()):
        if f.is_file() and f.name.upper().startswith(("LICENSE", "LICENCE", "COPYING", "NOTICE", "UNLICENSE")):
            texts.setdefault(f.read_text("utf-8", "replace").strip(), []).append(name)
for text, names in texts.items():
    out += ["", "-" * 80, ", ".join(names), "-" * 80, text]
Path(sys.argv[2]).write_text("\n".join(out) + "\n", "utf-8", newline="\n")
print(f"{len(seen) - 1} parts, {len(texts)} different texts")
