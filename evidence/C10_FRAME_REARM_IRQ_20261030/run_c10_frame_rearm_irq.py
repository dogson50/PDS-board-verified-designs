"""Short real SoC IRQ-controller/rearm check; no CPU or NPU-compute claim."""
import json
from pathlib import Path
import shutil

from run_c10_boot_placement import REPO, sha, write
from run_c10_k_replay import MODELSIM, step
from modelsim_result_gate import result_gate


def main():
    out = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/deployment_r1/frame_rearm_irq_r1')
    out.mkdir(exist_ok=False)
    files = [REPO / 'tests/rtl/c10_frame_rearm.sv',
             REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/soc_irq_controller.v',
             REPO / 'tests/tb_c10_frame_rearm_irq.sv']
    hashes = {str(p): sha(p) for p in files}
    write(out / 'PREPARED.json', {'status': 'PREPARED_NOT_PASS', 'source_sha256': hashes,
          'scope': 'REAL_SOC_IRQ_CONTROLLER_AND_ISOLATED_REARM_ONLY_SYNTHETIC_NPU_VISIBLE_SOURCE_NOT_CPU_FREERTOS_FULL74_OR_BOARD',
          'budget': 'One compile30s and single-core simulate10s; no PDS or full-system compilation'})
    ini = out / 'modelsim.ini';ini.write_text('[Library]\nwork = ' + (out / 'work').as_posix() + '\n')
    rows = [step(out, 'library', [MODELSIM / 'vlib.exe', 'work'], 10),
            step(out, 'compile', [MODELSIM / 'vlog.exe', '-sv', '-modelsimini', ini, *files], 30),
            step(out, 'simulate', [MODELSIM / 'vsim.exe', '-batch', '-modelsimini', ini,
                  '-onfinish', 'stop', 'work.tb_c10_frame_rearm_irq', '-do',
                  result_gate('C10_REARM_REAL_IRQ_PASS', out / 'qualification.done')], 10)]
    text = (out / 'simulate.log').read_text(errors='replace')
    if 'C10_REARM_REAL_IRQ_PASS generations=3 pending_claim_eoi=3' not in text:
        raise RuntimeError('missing complete IRQ qualification')
    for p, expected in hashes.items():
        if sha(Path(p)) != expected:raise RuntimeError('input changed ' + p)
    result = {'status': 'PASS_REAL_IRQ_CONTROLLER_REARM_MODEL_NOT_CPU_OR_FULL74',
              'source_sha256': hashes, 'steps': rows, 'generations': 3,
              'pending_claim_eoi': 3, 'sticky_level_rearmed': 3,
              'missing_eoi_blocks_reset': True, 'production_changes': False,
              'cpu_freertos_isr_reentry': 'PENDING', 'actual_two_full_frames': 'PENDING',
              'scope': 'REAL_SOC_IRQ_RTL_AND_ISOLATED_REARM_SYNTHETIC_NPU_IRQ_NOT_CPU_NPU_COMPUTATION_OR_BOARD'}
    write(out / 'RESULT.json', result)
    dest = REPO / 'evidence/C10_FRAME_REARM_IRQ_20261030';dest.mkdir(exist_ok=False)
    (dest / '.gitattributes').write_text('* -text -whitespace\n')
    for name in ['PREPARED.json', 'RESULT.json', 'compile.log', 'simulate.log', 'qualification.done']:
        shutil.copy2(out / name, dest / name)
    for p in [*files, Path(__file__)]:shutil.copy2(p, dest / p.name)
    write(dest / 'ARCHIVE.json', {'scope': result['scope'],
          'sha256': {p.name: sha(p) for p in dest.iterdir() if p.is_file()}})
    print(json.dumps({k: result[k] for k in ['status', 'generations', 'missing_eoi_blocks_reset']}))


if __name__ == '__main__':
    main()
