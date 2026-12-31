"""Checks that aura.conf lists every option with the default that the script has."""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
lua = (root / 'scripts/aura/lib/app.lua').read_text('utf-8')
block = lua[lua.index('opt = {'):lua.index('\tp = {')]
block = re.sub(r'--.*', '', block)
code = {k: v.strip("'") for k, v in re.findall(r"(\w+) = ('[^']*'|true|false|[\d.]+)", block)}
code = {k: {'true': 'yes', 'false': 'no'}.get(v, v) for k, v in code.items()}
conf = dict(line.split('=', 1) for line in (root / 'script-opts/aura.conf').read_text('utf-8').splitlines()
            if line and not line.startswith('#'))

wrong = [f'{k}: script {code.get(k)!r}, aura.conf {conf.get(k)!r}'
         for k in sorted(code.keys() | conf.keys()) if code.get(k) != conf.get(k)]
print('\n'.join(wrong) or f'{len(conf)} options match')
sys.exit(bool(wrong))
