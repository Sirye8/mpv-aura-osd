"""Makes the zip of a release and its sha256 in dist/. The key for OpenSubtitles.com comes from OPENSUBTITLES_KEY;
without it, only --no-key gives a zip, for a try."""
import hashlib
import os
import pathlib
import re
import sys
import zipfile

root = pathlib.Path(__file__).resolve().parent.parent
app = (root / 'scripts/aura/lib/app.lua').read_text('utf-8')
version = re.search(r"version = '([\d.]+)'", app).group(1)
tag = os.environ.get('GITHUB_REF_NAME', '') if os.environ.get('GITHUB_REF_TYPE') == 'tag' else ''
if tag and tag != f'v{version}':
    sys.exit(f'The tag is {tag}, but the script says it is version {version}')

key = os.environ.get('OPENSUBTITLES_KEY', '').strip()
if '--no-key' in sys.argv:
    key = ''
elif not re.fullmatch(r'\w{20,}', key):
    sys.exit('OPENSUBTITLES_KEY is missing or does not look like a key')

files = {}
for name in ('scripts', 'script-opts', 'fonts', 'licenses'):
    for path in sorted((root / name).rglob('*')):
        if path.is_file():
            files[path.relative_to(root).as_posix()] = path.read_bytes()
for name in ('LICENSE', 'NOTICE', 'README.md'):
    files[name] = (root / name).read_bytes()
files.pop('scripts/aura/lib/key.lua', None)
if key:
    files['scripts/aura/lib/key.lua'] = f"return '{key}'\n".encode()

out = root / 'dist' / f'mpv-aura-osd-v{version}.zip'
out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for name, data in files.items():
        z.writestr(zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0)), data, zipfile.ZIP_DEFLATED, 9)
total = hashlib.sha256(out.read_bytes()).hexdigest()
out.with_name(out.name + '.sha256').write_text(f'{total}  {out.name}\n', newline='\n')
print(f'{out.name}: {len(files)} files, {out.stat().st_size // 1024} KB, {"with" if key else "without"} a key')
