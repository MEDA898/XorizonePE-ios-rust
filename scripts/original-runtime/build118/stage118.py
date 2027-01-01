"""Strict reversible UI-only Build118 overlays on the exact staged B117 r2."""
from pathlib import Path
import hashlib, json, re, subprocess, sys
here = Path(__file__).resolve().parent
root = Path.cwd().resolve()
manifest = json.loads((here / 'manifest.json').read_text())

def need(ok, msg):
    if not ok:
        raise RuntimeError(msg)

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

need(manifest['base_commit'] == '5a1ec4622c6436c94fa17d15ea4361192af09505', 'B118 exact base')
name = 'ios/TelegramLinkButton.swift'
need(manifest['base_source_path'] == name, 'B118 exact scope')
source = root / name
need(source.is_file() and not source.is_symlink() and source.resolve() == source, 'B118 nonregular source')
items = manifest['patches']
need([x['file'] for x in items] == ['visuals-google.patch', 'visuals-linked-glass.patch'], 'B118 patch order')
cmd = ['git', 'apply', '--no-index', '--whitespace=error-all']
for item in items:
    patch = here / item['file']
    need(patch.is_file() and not patch.is_symlink() and sha(patch) == item['sha256'], 'B118 patch identity')
    need(not re.search(rb'(?m)^(rename from|rename to|copy from|copy to|GIT binary patch|old mode|new mode|new file mode|deleted file mode) ', patch.read_bytes()), 'B118 ordinary source diff')
    data = subprocess.check_output(cmd + ['--numstat', '-z', str(patch)], cwd=root)
    rows = [x.decode().split('\t', 2) for x in data.split(b'\0') if x]
    need(len(rows) == 1 and rows[0][0].isdecimal() and rows[0][1].isdecimal() and rows[0][2] == name, 'B118 one-file scope')

bounds = [manifest['before']] + [x['after'] for x in items]
mode = sys.argv[1] if len(sys.argv) == 2 else ''
if mode == 'verify':
    need(sha(source) == bounds[-1], 'B118 post mismatch')
elif mode in ('apply', 'reverse'):
    back = mode == 'reverse'
    steps = list(range(len(items)))
    if back:
        steps.reverse()
    for i in steps:
        need(sha(source) == bounds[i + int(back)], 'B118 preimage mismatch ' + items[i]['file'])
        patch = here / items[i]['file']
        args = cmd + (['--reverse'] if back else [])
        subprocess.run(args + ['--check', str(patch)], cwd=root, check=True)
        subprocess.run(args + [str(patch)], cwd=root, check=True)
        need(sha(source) == bounds[i + int(not back)], 'B118 postimage mismatch ' + items[i]['file'])
else:
    raise RuntimeError('usage: stage118.py apply|verify|reverse (staged root cwd)')
print('HPE118_UI_' + mode.upper() + '_PASS')
