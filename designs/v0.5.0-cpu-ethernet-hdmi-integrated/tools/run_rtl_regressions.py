"""Parallel real-RTL ModelSim regressions with isolated writable libraries."""
from pathlib import Path
import argparse
import concurrent.futures
import datetime
import hashlib
import json
import os
import re
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / 'project'
SRC = PROJECT / 'snapshot/source'
BIN = Path('A:/modletech64_2020.4/win64')
DEFAULT_TESTS = ['tb_l2_cache_core', 'tb_l2_cache_random', 'tb_l2_line_axi_bridge',
                 'tb_l2_axi_unified_line', 'tb_l2_axi_unified_dline',
                 'tb_l2_axi_unified_bypass', 'tb_l2_boot_burst', 'tb_boot_reload']

def run_one(name, run_dir, parameters):
    start = time.monotonic()
    scratch = PROJECT / '.modelsim_tmp' / run_dir.name / name
    scratch.mkdir(parents=True, exist_ok=True)
    log = run_dir / (name + '.log')
    ini = scratch / 'modelsim.ini'
    ini.write_text('[Library]\nwork = ' + (scratch / 'work').as_posix() + '\n', encoding='ascii')
    env = dict(os.environ, TEMP=str(scratch), TMP=str(scratch))
    sources = sorted(p for p in SRC.rglob('*') if p.suffix in ('.v', '.sv')
                     and 'ethernet' not in p.relative_to(SRC).parts
                     and p.name not in ('colorbar2hdmi_ddr_test.sv', 'colorbar_gen.sv'))
    tb = list((PROJECT / 'tests').glob(name + '.*'))
    assert len(tb) == 1, name
    if name.startswith(('tb_video_', 'tb_r0_')):
        vendor = Path('A:/pango/PDS_2025.2-ads/arch/vendor/pango/verilog/simulation/modelsim10.2c/common_lib')
        sources += [vendor / 'logos2_lib.vp', vendor / 'logos2_primitive.vp']
        primitives = vendor.parents[1]
        sources += [primitives / (n + '.v') for n in
                    ('GTP_ODDR_E1', 'GTP_IDDR_E1', 'GTP_IODELAY_E2',
                     'GTP_CLKBUFG', 'GTP_CLKBUFR', 'GTP_IOCLKBUF', 'GTP_INBUF', 'GTP_GRS')]
        sources += list((PROJECT / 'tests').glob('integrated_dma_fixture.sv'))
        sources += list((PROJECT / 'tests').glob('sd_card_read_model.sv'))
    if name == 'tb_branch_predictor_equivalence':
        sources += [PROJECT / 'tests/riscv_branch_predictor_reference.v']
    sim_args = ['-g' + p for p in parameters]
    if name == 'tb_cache_dma':
        sim_args += ['+BOOT=' + str(PROJECT / 'tests/cache_dma.memh')]
    commands = [
        [str(BIN / 'vlib.exe'), str(scratch / 'work')],
        [str(BIN / 'vlog.exe'), '-sv', '-modelsimini', str(ini), '-work', 'work',
         '+incdir+' + str(SRC / 'cpu/core'), '+incdir+' + str(SRC / 'soc'),
         '+incdir+' + str(PROJECT / 'tests'),
         *map(str, sources), str(tb[0])],
        [str(BIN / 'vsim.exe'), '-batch', '-modelsimini', str(ini),
         '-wlf', str(scratch / 'waves.wlf'), '-l', str(scratch / 'transcript'),
         '-onfinish', 'stop', 'work.' + name, *sim_args,
         '-do', 'onerror {quit -code 1}; run -all; quit -code 0']]
    status = 'FAIL'
    with log.open('w', encoding='utf-8') as out:
        out.write('Real candidate RTL; isolated ModelSim process; not board evidence.\n')
        out.flush()
        try:
            for cmd in commands:
                r = subprocess.run(cmd, cwd=str(PROJECT), env=env, stdout=out,
                                   stderr=subprocess.STDOUT, timeout=900)
                if r.returncode:
                    break
            else:
                status = 'PASS'
        except subprocess.TimeoutExpired:
            out.write('\nFAIL: wall-clock timeout\n')
    content = log.read_text(encoding='utf-8', errors='replace')
    witnesses = [l.strip() for l in content.splitlines() if 'PASS' in l]
    if not witnesses or re.search(r'\*\* (?:Error|Fatal):|Errors detected', content):
        status = 'FAIL'
    performance_status = None
    if name == 'tb_coremark_crc_smoke':
        # This is explicitly a one-iteration functional CRC regression. The
        # benchmark's 10-second rule is preserved as INVALID performance.
        expected = [('seedcrc','e9f5'), ('crclist','e714'),
                    ('crcmatrix','1fd7'), ('crcstate','8e3a'), ('crcfinal','e714')]
        crc_ok = all(re.search(label + r'\s*:\s*0x' + val, content) for label,val in expected)
        diagnostics = [l for l in content.splitlines() if 'UART:ERROR!' in l]
        expected_short = diagnostics and all('Must execute for at least 10 secs' in l for l in diagnostics)
        complete = 'COREMARK_CRC_SMOKE_COMPLETE' in content and 'ALIGNED_METRICS' in content
        no_sim_error = not re.search(r'\*\* (?:Error|Fatal):', content)
        status = 'PASS' if crc_ok and complete and expected_short and no_sim_error else 'FAIL'
        performance_status = 'INVALID: one iteration, less than 10 seconds'
        witnesses = ['COREMARK_CRC_SMOKE_' + status + ': e9f5/e714/1fd7/8e3a/e714; performance INVALID']
    result = dict(test=name, status=status, seconds=round(time.monotonic()-start, 2),
                  witnesses=witnesses, log=str(log.relative_to(ROOT)))
    if performance_status:
        result['performance_status'] = performance_status
    print(json.dumps(result), flush=True)
    return result

if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--jobs', type=int, default=8)
    ap.add_argument('--param', action='append', default=[])
    ap.add_argument('tests', nargs='*')
    args = ap.parse_args()
    # Windows clock resolution can give concurrent launches the same timestamp.
    run_name = datetime.datetime.now().strftime('rtl_%Y%m%d_%H%M%S_%f') + '_' + str(os.getpid())
    run_dir = ROOT / 'evidence/sim' / run_name
    run_dir.mkdir(parents=True)
    input_paths = sorted(set(SRC.rglob('*.v')) | set(SRC.rglob('*.sv')) |
                         set((PROJECT/'tests').glob('*')))
    manifest = {'parameters':args.param, 'jobs':args.jobs,
                'tests':args.tests or DEFAULT_TESTS,
                'files':{str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest()
                         for p in input_paths if p.is_file()}}
    (run_dir/'inputs_sha256.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futures = [pool.submit(run_one, name, run_dir, args.param) for name in (args.tests or DEFAULT_TESTS)]
        results = [f.result() for f in concurrent.futures.as_completed(futures)]
    (run_dir / 'results.json').write_text(json.dumps(results, indent=2), encoding='utf-8')
    raise SystemExit(any(r['status'] != 'PASS' for r in results))
