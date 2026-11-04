"""S45 nonquad32 rerun with the request-shape scoreboard cap updated to32.

R1 failure is retained: its scoreboard still required16. No numerical oracle,
address coverage, data/Fence check, model, firmware or DUT is changed from R1.
"""
import argparse
import importlib.util
from pathlib import Path
import shutil
import dma_qos_optimize as q

OLD=q.ROUND/'S45_NPU_READ_BURSTS_R1/nonquad32'
identity=q.read(OLD/'INPUT_MANIFEST.json')
assert q.sha(OLD/'launcher.py')==identity['files']['launcher.py']
spec=importlib.util.spec_from_file_location('s45_frozen_driver',OLD/'launcher.py')
s=importlib.util.module_from_spec(spec);spec.loader.exec_module(s)
s.OUT=q.ROUND/'S45_NPU_READ_BURSTS_R2'
s.VARIANTS={'nonquad32':dict(caps=[32]*6,camera_depth=32)}
s.__file__=str(Path(__file__).resolve())


def prepare():
    s.prepare()
    d,m=s.verify('nonquad32');old=q.read(OLD/'LOCAL_RESULT.json');assert old['passed']
    # All compiled local RTL and both testbench bytes must match before reuse.
    names=[n for n in m['files'] if n.startswith('rtl/') or n.startswith('tb_')]
    assert len(names)==6
    for name in names:assert q.sha(d/name)==q.sha(OLD/name)
    q.save(d/'LOCAL_RESULT.json',dict(old,manifest_sha256=q.sha(d/'INPUT_MANIFEST.json'),
        reused_evidence=str(OLD/'LOCAL_RESULT.json'),reused_evidence_sha256=q.sha(OLD/'LOCAL_RESULT.json'),
        all_compiled_local_inputs_byte_identical=True))
    q.save(s.OUT/'DRIVER_IDENTITY.json',dict(path=str(OLD/'launcher.py'),sha256=q.sha(OLD/'launcher.py'),
        first_round_manifest_sha256=q.sha(OLD/'INPUT_MANIFEST.json'),
        old_full_failure='scoreboard expected16 native beats at addr113fc300, while intended DUT cap32 emitted32; address matched'))


def full_prepare():
    v='nonquad32';d,m=s.verify(v);assert q.read(d/'LOCAL_RESULT.json')['passed']
    out=q.P125/'analysis/RESOURCE_S45_READ_NONQUAD32_R2';out.mkdir(exist_ok=False)
    old=q.read(s.BASE/'INPUT_MANIFEST.json');rows=[];changed=[]
    for row in old['inputs']:
        src=q.windows_path(row['path']);assert q.sha(src)==row['sha256']
        dst=out/row['role']/src.name;dst.parent.mkdir(exist_ok=True);assert not dst.exists()
        raw=(d/'rtl'/s.MOD).read_bytes() if src.name==s.MOD and row['role']=='rtl' else src.read_bytes()
        if src.name=='tb_graph74.sv' and row['role']=='rtl':
            before=b'if(expected_beats>(arrival_quad?64:16))expected_beats=arrival_quad?64:16;'
            after=b'if(expected_beats>(arrival_quad?64:32))expected_beats=arrival_quad?64:32;'
            assert raw.count(before)==1
            raw=raw.replace(before,after,1)
            assert raw.replace(after,before,1)==src.read_bytes()
        dst.write_bytes(raw)
        if q.sha(src)!=q.sha(dst):changed.append(dict(name=src.name,role=row['role'],old=q.sha(src),new=q.sha(dst)))
        rows.append(dict(row,path=q.linux_path(dst),sha256=q.sha(dst),selected_from=str(src),previous_sha256=q.sha(src)))
    assert {x['name'] for x in changed}=={s.MOD,'tb_graph74.sv'} and len(changed)==2
    shutil.copyfile(s.BASE/'runner.py',out/'runner.py');shutil.copyfile(__file__,out/'provenance/s45_nonquad32_r2_launcher.py')
    rows.append(dict(role='provenance',path=q.linux_path(out/'provenance/s45_nonquad32_r2_launcher.py'),sha256=q.sha(out/'provenance/s45_nonquad32_r2_launcher.py')))
    q.save(out/'INPUT_MANIFEST.json',dict(old,variant='resource_s45_read_nonquad32_r2',inputs=rows,
        runner_sha256=q.sha(out/'runner.py'),source_manifest=str(s.BASE/'INPUT_MANIFEST.json'),source_manifest_sha256=q.sha(s.BASE/'INPUT_MANIFEST.json'),
        changed_from_S44_R8=changed,firmware_changed=False,runner_identical_to_S44_R8=True,promoted=False,full74=False,
        independent_oracles_and_DDR_and_CPU_and_bench_unchanged=False,
        numeric_oracle_and_DDR_and_CPU_unchanged=True,
        native_request_scoreboard_change='Only client3 nonquad expected burst cap16->32; identical exact address, block/tail coverage, payload total and4KiB checks.',
        previous_failed_full_result=str(q.P125/'results/20261030_165211_graph74_resource_s45_read_nonquad32_r1/RESULT.json')))
    q.save(d/'FULL74_INPUT.json',dict(path=str(out),sha256=q.sha(out/'INPUT_MANIFEST.json'),changed=changed))
    print(out,flush=True)


if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('action',choices=['prepare','full_prepare','full','decision'])
    z=a.parse_args()
    if z.action=='prepare':prepare()
    elif z.action=='full_prepare':full_prepare()
    else:getattr(s,z.action)('nonquad32')
