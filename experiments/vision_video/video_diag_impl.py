"""One isolated RC2 passive diagnostic implementation. No board entry point."""
import argparse
import copy
import importlib.util
import re
import shutil
import subprocess
from pathlib import Path

import hdmi_centered as h
import video_diag as d

c, rc = h.c, h.rc
SOURCE = d.FROZEN
TEST = d.BASE / 'video_diag_r10'
OUT = d.BASE / 'rc2_video_diag_r1'
EVIDENCE = d.REPO / 'evidence/C10_RC2_VIDEO_CONVERGENCE_20261102'


def configure():
    h.OUT, h.EVIDENCE = OUT, EVIDENCE
    h.configure()


def prepare():
    h.rc2.no_other_heavy()
    test = c.read(TEST / 'RESULT.json')
    if test['status'] != 'PASS_DIRECTED_DIAGNOSTICS_NOT_BOARD_ROOTCAUSE' or not test['frozen_unchanged']:
        raise RuntimeError('extended boundary test not qualified')
    overlay = c.read(TEST / 'OVERLAY.json')
    for path, digest in overlay['locked'].items():
        if c.sha(path) != digest:
            raise RuntimeError('frozen candidate changed: ' + path)
    OUT.mkdir(exist_ok=False)
    manifest = copy.deepcopy(c.read(SOURCE / 'MANIFEST.json'))
    changed = set(overlay['edits'])
    copied = set()
    for group in ['inputs', 'rom_inputs', 'headers', 'firmware']:
        for item in manifest[group]:
            origin = Path(item['path'])
            target = OUT / origin.relative_to(SOURCE)
            target.parent.mkdir(parents=True, exist_ok=True)
            chosen = TEST / 'source' / origin.name if origin.name in changed else origin
            if target not in copied:
                if origin.suffix in ['.v', '.sv', '.fdc', '.scf', '.vh']:
                    d.write(target, rc.rtl_text(chosen).replace(SOURCE.as_posix(), OUT.as_posix()))
                else:
                    shutil.copy2(chosen, target)
                copied.add(target)
            item.update(path=str(target), sha256=c.sha(target), diag_origin=str(chosen), origin_sha256=c.sha(chosen))
    observer = OUT / 'source/vision_video_diag.sv'
    shutil.copy2(TEST / 'source/vision_video_diag.sv', observer)
    manifest['inputs'].append(dict(kind='design', path=str(observer), sha256=c.sha(observer)))
    script = rc.rtl_text(SOURCE / 'synth.tcl').replace(SOURCE.as_posix(), OUT.as_posix())
    at = script.index('add_constraint ')
    script = script[:at] + 'add_design {' + observer.as_posix() + '} -library work\n' + script[at:]
    # Six minutes compile plus eighteen minutes synthesis, with native stop_flow.
    script = script.replace('-timeout 24', '-timeout 18')
    d.write(OUT / 'synth.tcl', script)
    manifest.update(protected=dict(manifest['protected'], **overlay['locked']),
        baseline_resources=c.read(SOURCE / 'RESULT.json')['resources'],
        source_commit=subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=d.REPO, text=True).strip(),
        synthesis_script_sha256=c.sha(OUT / 'synth.tcl'),
        diagnostic_test=dict(path=str(TEST / 'RESULT.json'), sha256=c.sha(TEST / 'RESULT.json'),
                             scope='ModelSim1280x10 full-width/FIFO/bursts,1400B CAM0,FCS,20us packet period; not physicalPHY'),
        functional_delta='Passive observer and four debug glue files only; video datapath and HDMI inversion unchanged',
        physical_qualification='NOT_INHERITED_FROM_FROZEN_RC2',
        budgets=dict(synth_minutes=24, place_minutes=15, route_minutes=30, hold_minutes=15,
                     no_progress_minutes=10, lut_max=64000, ff_max=54000, drm_max=260, apm_max=156))
    for name in ['snapshot.bin', 'snapshot.elf', 'video_diag_snapshot.c']:
        dest = OUT / 'firmware' / name
        shutil.copy2(TEST / name, dest)
        manifest['firmware'].append(dict(path=str(dest), sha256=c.sha(dest), bytes=dest.stat().st_size))
    c.write(OUT / 'MANIFEST.json', manifest)
    c.write(EVIDENCE / 'MANIFEST.json', manifest)
    configure()
    rc.check_locked()
    rc.persist(dict(status='PREPARED', stages={}, manifest_sha256=c.sha(OUT / 'MANIFEST.json'),
                    board='NOT_RUN_NEW_CONFIGURATION_AUTHORIZATION_REQUIRED'))
    print('DIAGNOSTIC_IMPLEMENTATION_PREPARED', flush=True)


def synth():
    h.rc2.no_other_heavy()
    m = rc.check_locked()
    row = c.read(OUT / 'RESULT.json')
    if row['status'] != 'PREPARED' or 'synth' in row['stages']:
        raise RuntimeError('no repeated synthesis')
    if c.sha(TEST / 'RESULT.json') != m['diagnostic_test']['sha256']:
        raise RuntimeError('test evidence changed')
    row['status'] = 'RUNNING_SYNTH'
    rc.persist(row)
    result = c.step(OUT, 'synthesis', [c.PDS, '-file', OUT / 'synth.tcl'], 1500)
    log = rc.rtl_text(OUT / 'synthesis.log')
    valid = not result['exit_code'] and rc.imp.states(rc.PROJECT).get('Synthesize') == 'OK'
    valid = valid and 'UNIFIED_RC_SYNTH_COMPLETE' in log and not re.search(r'(?m)^E:', log)
    row['stages']['synth'] = result
    row['status'] = 'PASS_SYNTH_PENDING_INIT' if valid else 'FAIL_SYNTH'
    if valid:
        spec = importlib.util.spec_from_file_location('diag_resources', d.REPO / 'experiments/vision_native/run.py')
        native = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(native)
        row['resources'] = native.resource_values(log)
        row['deltas'] = {k: v-m['baseline_resources'][k] for k,v in row['resources'].items()}
        for ext in ['vm', 'adf', 'snr']:
            path = OUT / ('prj_tasks/syn_1/synthesize/' + c.TOP + ('' if ext=='snr' else '_syn') + '.' + ext)
            row[ext] = dict(path=str(path), sha256=c.sha(path), bytes=path.stat().st_size)
    rc.persist(row)
    if not valid:
        raise RuntimeError('first synthesis failure; preserve evidence')
    image = next(v['path'] for v in m['rom_inputs'] if v['relative_path'].endswith('boot_image.memh'))
    for name, tool, args in [
        ('boot_audit', 'audit_c10_boot_init.py', ['--netlist', row['vm']['path'], '--image', image, '--check-lanes', '--out', EVIDENCE / 'BOOT_INIT.json']),
        ('synth_timing', 'summarize_c10_synthesis_timing.py', ['--report', row['snr']['path'], '--out', EVIDENCE / 'SYNTHESIS_TIMING.json'])]:
        step = c.step(OUT, name, ['py', '-3', '-X', 'utf8', d.REPO / 'tools' / tool, *args], 120)
        if step['exit_code']:
            raise RuntimeError('INIT/timing audit failed')
    limits = m['budgets']
    if any(row['resources'][key]>limits[key+'_max'] for key in ['lut','ff','drm','apm']):
        row['status']='FAIL_RESOURCE_GATE';rc.persist(row)
        raise RuntimeError('diagnostic resource growth outside declared budget')
    row['status']='PASS_SYNTH_INIT'
    rc.persist(row)
    print(row['status'], row['resources'], flush=True)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['prepare','synth','map','dev_map','place','route','route_optimize',
                                         'phase_mapping','export','routed_constraints','sta','collect_sta','hdmi_coverage'])
    action=parser.parse_args().action
    if action=='prepare':
        prepare();return
    configure()
    if action=='synth':synth()
    elif action=='map':h.map_constraints()
    elif action in ['dev_map','place','route','route_optimize']:rc.physical(action)
    elif action=='export':h.rc2.export_video_physical(repair_format=True)
    elif action=='routed_constraints':h.rc2.routed_video_constraints()
    elif action in ['sta','collect_sta']:h.rc2.sta(collect_only=action=='collect_sta')
    else:getattr(h, action)()


if __name__=='__main__':main()
