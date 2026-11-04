"""Source-bound checks for software labels on the frozen routed RGB565 R15."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT=Path(__file__).resolve().parent
PROJECT=ROOT.parents[2]/'upstream/designs/v0.6.1-d750-lcd-touch-hdmi-in720p'
FATFS=PROJECT/'software/fatfs_cn'
PHYSICAL=Path('D:/PDS_builds/V061_20261028/I10C_SOC_RGB565_R15')
GCC=Path('C:/msys64/mingw64/bin/gcc.exe')

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--label',required=True)
    args=parser.parse_args()
    assert args.label.replace('_','').isalnum()
    out=ROOT/args.label; out.mkdir(exist_ok=False)
    environment=os.environ.copy()
    environment['PATH']=str(GCC.parent)+os.pathsep+environment.get('PATH','')
    cases={}
    def run(name,command):
        process=subprocess.run([str(p) for p in command],capture_output=True,env=environment,timeout=120)
        output=(process.stdout+process.stderr).decode(errors='replace')
        (out/(name+'.log')).write_text(output,encoding='utf-8')
        assert process.returncode==0,(name,output,process.returncode)
        cases[name]=output.strip()
    includes=[ROOT/'source/app',ROOT/'source/benchmark',ROOT/'tests/host_stubs',FATFS/'include']
    common=[GCC,'-std=c11','-O2','-g','-Wall','-Wextra','-static',
            '-Wl,--disable-dynamicbase,--image-base,0x140000000']
    for include in includes: common+=['-I',include]
    for name,file in [('labels','test_detection_labels.c'),('service','test_npu_service.c'),
                      ('metrics','test_metrics.c'),('ui','test_ui.c'),
                      ('benchmark','test_benchmark_service.c')]:
        exe=out/(name+'.exe')
        run(name+'_compile',[*common,ROOT/'tests'/file,'-o',exe])
        command=[exe]
        if name=='labels': command+=[out/'labels.ppm']
        if name=='ui': command+=[PROJECT/'sdcard/xingshu_v2/SYSTEM/FONTS/CHFONT.BIN',out]
        run(name,command)
    identities=json.loads((PHYSICAL/'INPUT_MANIFEST.json').read_text())['files']
    paths=['snapshot/npu_c10/p125_camera_reader.sv','snapshot/source/colorbar2hdmi_ddr_test.sv']
    for name in paths: assert sha(PHYSICAL/name)==identities[name],name
    reader=(PHYSICAL/paths[0]).read_text()
    top=(PHYSICAL/paths[1]).read_text()
    assert ".VIDEO_RGB565(1)" in top
    live=reader.split('if(VIDEO_RGB565)')[1].split('end else begin:g_rgb24')[0]
    assert ".rd_addr_i(video_base_i+32'(row)*5120),.rd_bytes_i(16'd2560)" in live
    assert 'row<360' in live
    sys.path.insert(0,str(ROOT.parent/'P269_R15_SD_PACKAGE_R1/host_deps'))
    from PIL import Image
    for ppm in out.glob('*.ppm'):
        with Image.open(ppm) as image: image.save(ppm.with_suffix('.png'))
    record=dict(status='PASS_LOCAL_CPU_HANDOFF_LABELS_SERVICE_UI_METRICS',cases=cases,
                frozen_rtl={name:sha(PHYSICAL/name) for name in paths},
                rtl_changed=False,board_verified=False,
                npu_input_rows_unchanged=True,
                sources={str(p):sha(p) for p in sorted((ROOT/'source').rglob('*')) if p.is_file()},
                tests={str(p):sha(p) for p in sorted((ROOT/'tests').rglob('*')) if p.is_file()})
    (out/'RESULT.json').write_text(json.dumps(record,indent=2)+'\n',encoding='ascii')
    print(json.dumps({name:value for name,value in cases.items() if not name.endswith('_compile')},indent=2))

if __name__=='__main__': main()
