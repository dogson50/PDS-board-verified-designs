"""Retain passed offline inputs and first failures; never accesses hardware."""
import hashlib
import json
from pathlib import Path
import shutil

REPO=Path(__file__).resolve().parents[2]
BASE=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
OUT=REPO/'evidence/C10_RC2_NPU_FULL74_BOARD_20261102'


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def read(path):
    return json.loads(Path(path).read_text('utf-8-sig'))


def main():
    assert not (OUT/'OFFLINE.json').exists()
    files=[]

    def copy(source,relative):
        target=OUT/relative
        target.parent.mkdir(parents=True,exist_ok=True)
        assert not target.exists()
        shutil.copy2(source,target)
        assert sha(source)==sha(target)
        files.append(dict(path=relative,bytes=target.stat().st_size,sha256=sha(target)))

    for revision,names in [(1,['compile.stdout','compile.stderr']),
                           (2,['compile.stdout','compile.stderr','reference.stdout','reference.stderr'])]:
        folder=BASE/('npu_full74_board_20261102_r%d'%revision)
        for name in names:
            copy(folder/name,'preserved_failures/r%d/'%revision+name)
    for phase,label in [('stage','npu_full74_stage_20261102_r1'),('precheck','npu_full74_precheck_20261102_r1')]:
        folder=BASE/'board_health_20261102'/label
        t=read(folder/'TRANSPORT.json')
        assert t['exit_code']==0 and sha(t['source'])==t['source_sha256']
        for name in ['stdout','stderr']:
            assert sha(folder/name)==t[name+'_sha256']
        for name in ['TRANSPORT.json','stdout','stderr']:
            copy(folder/name,'transport/'+phase+'/'+name)
    package=BASE/'npu_full74_board_20261102_r3/board_package'
    copy(package/'PACKAGE.json','package_r1/PACKAGE.json')
    row=dict(status='FULL74_OFFLINE_READY_NOT_CPU_SIM_BOARD_SD_OR_FACE',
        package_manifest_sha256=sha(package/'PACKAGE.json'),
        preserved_failures=['r1 C++ helper equal name collided with std::equal overload; compile only',
            'r2 frozen quant_offset=-1 for6unactivated heads; originalACT is quant there. Corrected oracle indexing and require quant==ACT; no Golden changed'],
        stage_and_precheck_board_actions=0,
        face=dict(readonly_git_ls_remote_main='ad736a5ea126b0224f4c5ed36041dc438f7321cd',
                  same_as_previous_no_face_tree_audit='evidence/C10_RC2_VIDEO_BOARD_20261102/SOC_AUDIT.json',
                  no_new_face_model_qualification=True),files=files)
    (OUT/'OFFLINE.json').write_text(json.dumps(row,indent=2)+'\n','utf-8')
    print(json.dumps(dict(status=row['status'],archived_files=len(files))))


if __name__=='__main__':
    main()
