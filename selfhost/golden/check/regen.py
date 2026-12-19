#!/usr/bin/env python3
"""selfhost/golden/check/regen.py: write summary.txt, the expected `vfy --summary` lines.

For every repo .rul that the Rust `rul check --json [--module|--shared]` accepts, one line
`<mode> <path> <summary>` (mode: exe, module or shared; path relative to the repo root) with the
fields of the Rust JSON report in the `vfy --summary` format. Needs the Rust `rul` (RUL=path,
default target/release/rul). selfhost/check_summary.sh compares against it without Rust.
"""
import glob, json, os, subprocess
R = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
RUL = os.environ.get('RUL', os.path.join(R, 'target', 'release', 'rul'))
files = sorted(f for f in glob.glob(R + '/**/*.rul', recursive=True)
               if '/build/' not in f and '/target/' not in f
               # the selfhost tools themselves change with every edit, so they are left out
               and os.path.dirname(f) != os.path.join(R, 'selfhost'))
out = []
for mode in ('exe', 'module', 'shared'):
    flag = [] if mode == 'exe' else ['--' + mode]
    for f in files:
        r = subprocess.run([RUL, 'check', '--json'] + flag + [f], capture_output=True, text=True)
        try:
            j = json.loads(r.stdout.strip().splitlines()[-1])
        except Exception:
            continue
        if j.get('status') != 'ok':
            continue
        sc = j['static_cost']
        cost = 'none' if sc is None else '%d,%d,%d,%d,%d' % (
            sc['worst_case_steps'], sc['max_call_depth'], sc['max_stack_units'],
            sc['max_stack_bytes'], sc['max_region_bytes'])
        out.append('%s %s nodes=%d fg=%d shape=%s elem=%s zbc=%s cost=%s cap=%s ffi=%d' % (
            mode, os.path.relpath(f, R), j['node_count'], j['fusion_groups'], j['output_shape'],
            j['output_elem'], str(j['zero_runtime_bounds_checks']).lower(), cost,
            j['capability_mask'], j['ffi_import_count']))
open(os.path.join(os.path.dirname(__file__), 'summary.txt'), 'w').write('\n'.join(out) + '\n')
print(len(out), 'lines')
