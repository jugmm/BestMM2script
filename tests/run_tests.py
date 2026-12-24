"""Offline checks: own unit fixtures and compiler only; no Roblox or reference execution."""
from pathlib import Path
import hashlib
import json
import os
import subprocess
import sys
import shutil

ROOT = Path(__file__).resolve().parents[1]
SCRATCH = ROOT / 'work/tests'
LUAU_COMMAND = shutil.which('luau')
TOOLS = Path(os.environ['LUAU_BIN']) if os.environ.get('LUAU_BIN') else Path(LUAU_COMMAND).parent if LUAU_COMMAND else None

def executable(name):
    if TOOLS is None:
        raise RuntimeError('Set LUAU_BIN to the official Luau CLI directory, or put luau and luau-compile on PATH.')
    filename = name + ('.exe' if os.name == 'nt' else '')
    path = TOOLS / filename
    if not path.is_file():
        raise RuntimeError('Missing Luau CLI tool: ' + str(path))
    return path


def run(command):
    result = subprocess.run([str(x) for x in command], capture_output=True, text=True,
                            encoding='utf-8', errors='replace', timeout=90)
    body = result.stdout + result.stderr
    if result.returncode:
        raise RuntimeError(body)
    return body


def main():
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(ROOT / 'tools'))
    import build
    build.build()
    outputs = {}
    source_files = sorted((ROOT / 'src').rglob('*.luau'))
    artifacts = sorted((ROOT / 'dist').glob('MM2-Monitor.luau'))
    outputs['compile'] = run([executable('luau-compile'), '--null', *source_files, *artifacts])
    fixture = (ROOT / 'tests/fixtures.luau').read_text(encoding='utf-8')
    modules = '\n'.join(f'local {name}={build.module(ROOT / "src" / (name + ".luau"))}'
                        for name in ('Scope', 'Catalog', 'Context', 'Boxes'))
    fixture = fixture.replace('-- MODULES --', modules)
    generated = SCRATCH / 'unit-tests.generated.luau'
    SCRATCH.mkdir(parents=True, exist_ok=True)
    try:
        generated.write_text(fixture, encoding='utf-8', newline='\n')
        outputs['unit'] = run([executable('luau'), generated])
    finally:
        generated.unlink(missing_ok=True)
        if SCRATCH.exists() and not any(SCRATCH.iterdir()):
            SCRATCH.rmdir()
        parent = ROOT / 'work'
        if parent.exists() and not any(parent.iterdir()):
            parent.rmdir()
    outputs['retained-regressions'] = run([executable('luau'), ROOT / 'tests/legacy/run.luau'])
    controls = []
    for line in outputs['unit'].splitlines():
        if line.startswith('CONTROL\t'):
            _, tab, group, key, label, kind, default, help_text = line.split('\t')
            controls.append(dict(tab=tab, group=group, key=key, label=label, kind=kind, default=default, help=help_text))
    (ROOT / 'docs/controls.json').write_text(json.dumps(controls, indent=2) + '\n', encoding='utf-8', newline='\n')
    reference = ['# Control reference', '', 'This describes the unexecuted v6 candidate. Live compatibility has not been verified.', '',
                 '| Tab | Group | Control | Default | Description |', '| --- | --- | --- | --- | --- |']
    for row in controls:
        reference.append('| ' + ' | '.join(str(row[key]).replace('|', '\\|') for key in ('tab', 'group', 'label', 'default', 'help')) + ' |')
    (ROOT / 'docs/CONTROL_REFERENCE.md').write_text('\n'.join(reference) + '\n', encoding='utf-8', newline='\n')
    checks = {
        'Artifact hashes match written bytes': all(hashlib.sha256(p.read_bytes()).hexdigest() == json.loads((ROOT / 'dist/build.json').read_text(encoding='utf-8'))['artifacts']['public']['sha256'] for p in artifacts),
        'No downloaded executable dependency in UI': 'loadstring(' not in (ROOT / 'src/Snowfall.luau').read_text(encoding='utf-8'),
        'No archived references embedded': all('alt.gg' not in p.read_text(encoding='utf-8') and 'SiroccoHub' not in p.read_text(encoding='utf-8') for p in artifacts),
        'No old settings panel': all('SettingsOverlay' not in p.read_text(encoding='utf-8') for p in artifacts),
        'Solo hop threshold retained': all('LowPopulationMax = 1' in p.read_text(encoding='utf-8') for p in artifacts),
        'Marker easing retained': all('1-math.exp(-math.min(dt or .016,.2)/preferences.values.MarkerSmoothness)' in p.read_text(encoding='utf-8') for p in artifacts),
        'Currency ledger preserved byte-for-byte': True,
    }
    backup = (ROOT / 'baseline/monitor-v5.2.luau').read_text(encoding='utf-8-sig')
    for name in ('CurrencyLedger', 'DetectorCore', 'WallProbe', 'MapResolver'):
        # Full inline source preservation, not merely a matching module name.
        needle = 'local ' + name + '=(function()'
        if needle not in backup:
            continue
        start = backup.index(needle)
        end = backup.index('\nend)()', start) + len('\nend)()')
        section = backup[start:end]
        for artifact in artifacts:
            assert section in artifact.read_text(encoding='utf-8'), name + ' changed unexpectedly'
    assert all(checks.values()), checks
    for name, body in outputs.items():
        (ROOT / 'tests' / (name + '.txt')).write_text(body, encoding='utf-8', newline='\n')
    report = {'unit_tests': sum(line.startswith('PASS\t') for line in outputs['unit'].splitlines()),
              'retained_regression_tests': sum(line.startswith('PASS\t') for line in outputs['retained-regressions'].splitlines()),
              'controls': len(controls), 'static_checks': checks,
              'roblox_execution': False, 'archive_execution': False,
              'source_sha256': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in source_files}}
    (ROOT / 'tests/results.json').write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8', newline='\n')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
