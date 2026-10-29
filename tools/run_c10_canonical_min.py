"""Minimal canonical encoder dependency probe using unmodified production RTL."""
import json
import argparse
from pathlib import Path
import shutil

import run_c10_retirement_cadence as cadence
from run_c10_boot_placement import REPO,read,write,sha
from run_c10_sd_cpu import wsl
from modelsim_result_gate import result_gate

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--visibility-control',action='store_true')
args=parser.parse_args()
out=cadence.ROOT/('canonical_min_visibility_r1' if args.visibility_control else 'canonical_min_r1')
out.mkdir(exist_ok=False)
manifest=read(cadence.ROOT/'full74/PREPARED.json')
lookup={Path(p).name:Path(p) for p in manifest['rtl_inputs_sha256']}
sources=[lookup['p125_retire_pixels.sv'],lookup['p125_feature_mirror_packets_external.sv'],REPO/'tests/tb_c10_canonical_encode_min.sv']
for p in sources[:2]:
    if sha(p)!=manifest['rtl_inputs_sha256'][str(p)]:raise RuntimeError('production input changed')
write(out/'INPUTS.json',{'scope':'Only canonical combinational encoding, first32 packets, all3 representations, actual mirror ready topology; RAM read ports intentionally tied zero, no storage/pixel/Full74 qualification.',
    'source_sha256':{str(p):sha(p) for p in sources},'silu_sha256':sha(cadence.OUT/'silu.mem')})
cadence.MARKER='CANONICAL_MIN_PASS'
rows={}
for tool in (['verilator'] if args.visibility_control else ['modelsim','verilator']):
    target=out/tool;target.mkdir();shutil.copy2(cadence.OUT/'silu.mem',target/'silu.mem')
    try:
        if tool=='modelsim':
            model=Path('A:/modletech64_2020.4/win64');ini=target/'modelsim.ini'
            ini.write_text('[Library]\nwork = '+(target/'work').as_posix()+'\n')
            cadence.step(target,'library',[model/'vlib.exe','work'])
            cadence.step(target,'compile',[model/'vlog.exe','-sv','-modelsimini',ini,*sources])
            command=[model/'vsim.exe','-batch','-modelsimini',ini,'-onfinish','stop',
                'work.tb_c10_canonical_encode_min','-do',result_gate(cadence.MARKER,target/'qualification.done')]
        else:
            cadence.step(target,'compile',['wsl','-d','Ubuntu-A','--','verilator','--binary','--timing','-Wno-fatal',
                *(['--public-flat-rw'] if args.visibility_control else []),
                '--top-module','tb_c10_canonical_encode_min','-j','4','--Mdir',wsl(target/'obj'),'-o','sim',*[wsl(p) for p in sources]])
            command=['wsl','-d','Ubuntu-A','--cd',wsl(target),'--','./obj/sim']
        cadence.step(target,'simulate',command,cadence.MARKER)
    except RuntimeError as error:
        rows[tool]={'status':'FAIL','message':str(error)}
    else:rows[tool]=read(target/'simulate.json')
    write(out/'RESULT.json',{'scope':read(out/'INPUTS.json')['scope'],'tools':rows,'full74_soc_qualified':False})
print(json.dumps(rows),flush=True)
