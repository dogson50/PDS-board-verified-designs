"""Prepare a relocated PDS build without changing or running the frozen project."""
import argparse
import json
from pathlib import Path
import shutil
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--stage', choices=('compile', 'synthesize', 'physical'), default='synthesize')
    args = parser.parse_args()
    output = args.output.resolve()
    assert not output.exists(), 'Use a fresh build directory'
    shutil.copytree(ROOT / 'project', output)
    project = output / 'D750_LCD_TOUCH.pds'
    tree = ET.parse(project)
    # Generated output references/state are not portable; all input options stay intact.
    for parent in tree.iter():
        for child in list(parent):
            if child.tag == 'outputs':
                parent.remove(child)
    for state in tree.findall('.//state'):
        state.set('value', 'INVALID')
    tree.getroot().set('status', 'initial')
    tree.write(project, encoding='utf-8', xml_declaration=True)
    lines = ['cd {' + output.as_posix() + '}', 'open_project {' + project.as_posix() + '}',
             'set_option max_threads 4',
             'launch_tasks [get_tasks syn_1] -to_action compile',
             'wait_on_tasks [get_tasks syn_1] -to_action compile']
    if args.stage != 'compile':
        lines += ['set_option -options {fanout_guide 64 max_path 1000 nworst 1 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]',
                  'launch_tasks [get_tasks syn_1] -to_action synthesize',
                  'wait_on_tasks [get_tasks syn_1] -to_action synthesize']
    if args.stage == 'physical':
        recorded = (ROOT / 'evidence/physical/original_route.tcl').read_text()
        settings = recorded.split('puts D750_PHYSICAL_NORMAL16_CONFIGURED')[0].splitlines()[1:]
        lines += settings
        lines += ['set_option -options {max_path 1000 nworst 1 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]',
                  'foreach action {dev_map place route route_optimize report_timing} {',
                  '    launch_tasks [get_tasks pnr_1] -to_action $action',
                  '    wait_on_tasks [get_tasks pnr_1] -to_action $action',
                  '    save_project', '}',
                  'puts {Timing reports require qualification before generating a new bitstream.}']
    lines += ['save_project', 'exit', '']
    script = output / 'run_local.tcl'
    script.write_text('\n'.join(lines), encoding='utf-8')
    print(json.dumps(dict(prepared=True, eda_started=False, project=str(project),
        tcl=str(script), stage=args.stage,
        command='"<PDS-bin>/pds_shell.exe" -file "' + str(script) + '" -work_dir "' + str(output) + '"'), indent=2))


if __name__ == '__main__':
    main()
