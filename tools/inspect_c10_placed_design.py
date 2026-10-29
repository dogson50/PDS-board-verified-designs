"""Export placed macros and estimated paths without changing the PDS project."""
import argparse
import json
from pathlib import Path
import subprocess
import time

from run_c10_boot_placement import PDS, ROOT, TOP, sha


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--synth-dir', type=Path, required=True)
    ap.add_argument('--placement-dir', type=Path, required=True)
    ap.add_argument('--net', help='Only export the connectivity region of this measured net')
    args = ap.parse_args()
    synth, placement = args.synth_dir.resolve(), args.placement_dir.resolve()
    if synth.parent != ROOT or placement.parent != ROOT:
        raise RuntimeError('unexpected experiment directory')
    result = json.loads((placement / 'RESULT.json').read_text(encoding='utf-8-sig'))
    if result.get('active_stage') or result['stages'].get('place', {}).get('project_action_state') != 'OK':
        raise RuntimeError('completed placement required')
    project = synth / 'capacity_soc.pds'
    placed = synth / f'prj_tasks/pnr_1/place_route/{TOP}_plc.adf'
    before = {str(p): sha(p) for p in (project, placed)}
    if args.net and args.net != 'g_npu.u_npu_endpoint/engine/shared/compute/N34513':
        raise RuntimeError('only the audited capture net may be queried')
    out = placement / ('capture_net_inspection' if args.net else 'readonly_inspection')
    out.mkdir(exist_ok=False)
    script = out / 'inspect.tcl'
    commands = f'''set net_name {{{args.net}}}
set code [catch {{generate_constraint -file {{{(out / 'capture_net_region.pcf').as_posix()}}} -reg_net $net_name}} message]
puts "CAPTURE_NET_REGION code=$code message=$message"
set code [catch {{generate_constraint -file {{{(out / 'capture_net_logic.pcf').as_posix()}}} -logic -detail -reg_net $net_name}} message]
puts "CAPTURE_NET_LOGIC code=$code message=$message"
''' if args.net else f'''foreach kind {{APM DRM}} {{
    set code [catch {{generate_constraint -file [file join {{{out.as_posix()}}} placed_$kind.pcf] -dev_unit $kind}} message]
    puts "MACRO_EXPORT kind=$kind code=$code message=$message"
}}
puts "PLACED_PATHS_BEGIN"
set code [catch {{report_path_timing -max_path 100 -nworst 1 -report_exception TRUE -report_max_skew}} message]
puts "PLACED_PATHS_END code=$code message=$message"
'''
    script.write_text(f'''open_project {{{project.as_posix()}}}
set_option max_threads 8
open_design -action place
{commands}
puts "READONLY_INSPECTION_COMPLETE_NO_SAVE_NO_ROUTE"
exit
''', encoding='utf-8')
    started = time.monotonic()
    log = out / 'inspect.log'
    with log.open('wb') as stream:
        run = subprocess.run([str(PDS), '-file', str(script)], cwd=out,
                             stdout=stream, stderr=subprocess.STDOUT, timeout=300)
    unchanged = all(sha(Path(path)) == digest for path, digest in before.items())
    exports = {p.name: {'sha256': sha(p), 'bytes': p.stat().st_size}
               for p in out.glob('*.pcf') if p.stat().st_size}
    text = log.read_text(errors='replace')
    record = {'scope': 'READONLY_PLACEMENT_EXPORT_AND_ESTIMATED_TIMING_NOT_ROUTED_STA',
              'status': 'PASS_EXPORT_ONLY' if run.returncode == 0 and unchanged and len(exports) == 2
                        and 'READONLY_INSPECTION_COMPLETE_NO_SAVE_NO_ROUTE' in text else 'INCOMPLETE',
              'seconds': round(time.monotonic() - started, 3), 'exit_code': run.returncode,
              'inputs': before, 'project_and_placed_adf_unchanged': unchanged,
              'exports': exports, 'log_sha256': sha(log), 'script_sha256': sha(script)}
    if args.net:
        record['queried_net'] = args.net
        record['scope'] = 'READONLY_NET_CONNECTIVITY_PLACED_REGION_NOT_ROUTED_STA'
    (out / 'RESULT.json').write_text(json.dumps(record, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(record, indent=2))
    return 0 if record['status'] == 'PASS_EXPORT_ONLY' else 1


if __name__ == '__main__':
    raise SystemExit(main())
