"""Qualify faster execution of the unchanged native-address CPU/SD window."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess

from run_c10_boot_placement import REPO, read, sha, write
from run_c10_sd_cpu import wsl
import run_c10_segment_window as window

OUT = window.EXP/'cpu_fast_model_r1'
OBJ = '/tmp/c10-cpu-fast-model-20261030-r1-obj'
FROZEN = REPO/'evidence/C10_SEGMENT_WINDOW_20261030'


def step(name, command, markers=(), budget=240, cwd=OUT):
    window.OUT=OUT
    return window.step(name, command, markers, budget, cwd=cwd)


def prepare():
    source=read(FROZEN/'PREPARED.json')
    rtl=read(window.CPU/'PREPARED.json')
    if sha(Path(source['card']['path']))!=source['card']['sha256']:
        raise RuntimeError('original card image changed')
    sources=[Path(p) for p in rtl['rtl_sources'] if Path(p).name!='tb_crc_cpu.sv']
    for p in sources:
        if sha(p)!=rtl['sha256'][str(p)]:raise RuntimeError('qualified RTL changed '+str(p))
    OUT.mkdir(exist_ok=False)
    original=(FROZEN/'tb_segment_window.sv').read_text()
    anchor=' defparam cpu.u_peripherals.u_axi2sd.INIT_PRECLOCKS=80;'
    if original.count(anchor)!=1:raise RuntimeError('effective INIT binding anchor')
    (OUT/'tb_segment_window.sv').write_text(original.replace(anchor,''))
    shutil.copy2(FROZEN/'sd_file_card_model.sv',OUT/'sd_file_card_model.sv')
    base=next(p for p in sources if p.name=='AXI2SD.v')
    text=base.read_text();param='parameter integer INIT_PRECLOCKS = 64000,'
    if text.count(param)!=1:raise RuntimeError('INIT default anchor')
    (OUT/'AXI2SD_bound80.v').write_text(text.replace(param,'parameter integer INIT_PRECLOCKS = 80,'))
    sources=[OUT/'AXI2SD_bound80.v' if p==base else p for p in sources]
    sources.extend([OUT/'sd_file_card_model.sv',OUT/'tb_segment_window.sv'])
    (OUT/'sources.f').write_text('\n'.join(wsl(p) for p in sources)+'\n')
    artifacts=read(FROZEN/'FIRMWARE.json')
    for name in ['boot.memh','firmware.elf','firmware.bin']:
        p=next(Path(p) for p in artifacts['sha256'] if Path(p).name==name)
        if sha(p)!=artifacts['sha256'][str(p)]:raise RuntimeError('frozen firmware changed')
        shutil.copy2(p,OUT/name)
    for name in ['expected.memh','expected.bin']:
        p=next(Path(p) for p in source['input_sha256'] if Path(p).name==name)
        if sha(p)!=source['input_sha256'][str(p)]:raise RuntimeError('frozen expectation changed')
        shutil.copy2(p,OUT/name)
    write(OUT/'PREPARED.json',{'status':'PREPARED_NOT_PASS',
          'source_sha256':{str(p):sha(p) for p in sources+[OUT/'boot.memh',OUT/'firmware.bin',OUT/'expected.memh']},
          'card':source['card'],'model_sim_nominal':read(FROZEN/'nominal.json'),
          'scope':'SAME baremetal CPU125/SD/DMA/DDR original133632B window, all original assertions. No full model or NPU/FreeRTOS/BOARD claim.',
          'binding':'SIM_ONLY effective INIT_PRECLOCKS80 identical to ModelSim; local default replaces unsupported hierarchical defparam; production RTL unchanged.',
          'hypothesis':'Dropping global public-flat-rw from CPU-only model allows safe optimization. Exact DDR bytes/guards/CPU CRC/negative gates must still pass.',
          'budget':'One compile240s, each case240s. No repeat build on unchanged sources. Full-model expansion only if measured speed supports bounded execution.'})


def identity():
    m=read(OUT/'PREPARED.json')
    for p,digest in m['source_sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('input changed '+p)
    return m


def build():
    identity()
    step('version',['wsl','-d','Ubuntu-A','--','verilator','--version'])
    step('compile',['wsl','-d','Ubuntu-A','--','verilator','--binary','--timing','--assert',
         '-Wno-fatal','-j','4','--top-module','tb_segment_window','-Mdir',OBJ,'-o','sim',
         '+incdir+'+wsl(window.SOC),'-f',wsl(OUT/'sources.f')])
    row=step('sim_hash',['wsl','-d','Ubuntu-A','--','sha256sum',OBJ+'/sim'])
    row['sim_sha256']=(OUT/'sim_hash.log').read_text(errors='replace').splitlines()[-1].split()[0]
    write(OUT/'SIM.json',row)


def build_o3():
    identity()
    step('compile_o3',['wsl','-d','Ubuntu-A','--','bash',wsl(REPO/'tools/build_c10_cpu_fast_o3.sh'),
         OBJ,OBJ+'-o3'])
    row=step('sim_hash_o3',['wsl','-d','Ubuntu-A','--','sha256sum',OBJ+'-o3/sim'])
    row['sim_sha256']=(OUT/'sim_hash_o3.log').read_text(errors='replace').splitlines()[-1].split()[0]
    write(OUT/'SIM_O3.json',row)


def execute(case, o3=False):
    name=case+('_o3' if o3 else '')
    m=identity();cwd=OUT/name;cwd.mkdir(exist_ok=False)
    for artifact in ['boot.memh','expected.memh']:shutil.copy2(OUT/artifact,cwd/artifact)
    flags={'nominal':[],'bresp':['+inject_bresp'],'zero_corrupt':['+corrupt_zero']}[case]
    row=step(name,['wsl','-d','Ubuntu-A','--cd',wsl(cwd),'--','timeout','--signal=TERM',
         '--kill-after=5s','240s',OBJ+('-o3' if o3 else '')+'/sim','+SD_IMAGE='+wsl(Path(m['card']['path'])),*flags],
         [window.CASES[case]],budget=250,cwd=cwd)
    metrics=read(cwd/'metrics.json')
    if ((cwd/'qualification.done').read_text().strip()!=window.CASES[case] or
        metrics!=read(FROZEN/(case+'_metrics.json'))):
        raise RuntimeError('independent completion/transaction/cycle mismatch')
    row.update(status='PASS_CROSS_TOOL_EXACT_WINDOW_NOT_FULL_MODEL',metrics=metrics)
    write(OUT/(name+'.json'),row)
    if case=='nominal':
        print(json.dumps({'speedup':m['model_sim_nominal']['seconds']/row['seconds'],
                          'seconds':row['seconds'],'cpu_cycles':metrics['cycles']}),flush=True)


def archive():
    m=identity(); cases={}
    for case in window.CASES:
        row=read(OUT/(case+'.json'))
        if (row['exit_code']!=0 or sha(OUT/(case+'.log'))!=row['log_sha256'] or
            read(OUT/case/'metrics.json')!=read(FROZEN/(case+'_metrics.json')) or
            (OUT/case/'qualification.done').read_text().strip()!=window.CASES[case]):
            raise RuntimeError('cross-tool evidence mismatch '+case)
        cases[case]=row
    # Preserve the first O3 log name; it came from a now-fixed loop variable.
    o3=read(OUT/'expected.memh.json')
    if (o3['exit_code']!=0 or sha(OUT/'expected.memh.log')!=o3['log_sha256'] or
        read(OUT/'nominal_o3/metrics.json')!=cases['nominal']['metrics'] or
        (OUT/'nominal_o3/qualification.done').read_text().strip()!=window.CASES['nominal']):
        raise RuntimeError('O3 completion mismatch')
    dest=REPO/'evidence/C10_CPU_SIM_ACCELERATION_20261030'
    dest.mkdir(exist_ok=False)
    (dest/'.gitattributes').write_text('* -text -whitespace\n')
    for p in OUT.iterdir():
        if p.suffix in ['.json','.log','.sv','.v','.f']:
            shutil.copy2(p,dest/p.name)
    for case in [*window.CASES,'nominal_o3']:
        for name in ['metrics.json','qualification.done']:
            shutil.copy2(OUT/case/name,dest/(case+'_'+name))
    for name in ['run_c10_model_cpu_fast.py','build_c10_cpu_fast_o3.sh']:
        shutil.copy2(REPO/'tools'/name,dest/name)
    write(dest/'RESULT.json',{'status':'PASS_CROSS_TOOL_EXACT_WINDOW_WITH_TWO_NEGATIVES',
          'scope':m['scope'],'production_rtl_changed':False,'cases':cases,
          'modelsim_seconds':m['model_sim_nominal']['seconds'],
          'verilator_seconds':cases['nominal']['seconds'],
          'speedup':m['model_sim_nominal']['seconds']/cases['nominal']['seconds'],
          'o3_seconds':o3['seconds'],'o3_negative_cases':'NOT_RUN_DEFAULT_BUILD_NEGATIVES_PASS',
          'o3_log_note':'expected.memh.json/log record nominal_o3; cwd/done/metrics checked. Original names retained, no rerun.',
          'full_model_cpu_sd':'PENDING','freertos':'NOT_RUN','npu':'NOT_RUN','board':'PENDING',
          'retained_external':str(OUT),'ext4_objects_retained':[OBJ,OBJ+'-o3'],
          'sha256':{p.name:sha(p) for p in dest.iterdir() if p.is_file()}})
    (dest/'SUMMARY_CN.md').write_text(
        '# CPU/SD仿真执行加速\n\n'
        '同一固件、SD镜像、133632B实际DDR窗口及全部断言，ModelSim202.218秒与'
        'Verilator33.203秒的CPU周期、SD/AXI事务、CRC和完成标记逐项相同，提速6.09倍。'
        'BRESP17.657秒、ZERO破坏32.859秒均被实际CPU拒绝。默认编译9.235秒。\n\n'
        '仅移除CPU-only仿真的全局public-flat-rw；隔离AXI2SD默认参数80替代Verilator'
        '不支持的多层defparam，与ModelSim有效参数相同。正式RTL、固件和协议没有修改。'
        'O3同输入31.031秒通过，额外收益约6.5%，不再扫描编译参数；其首份原始日志名称'
        'expected.memh.*来自已修复脚本变量，cwd/metrics/done已核对。\n\n'
        '资格仍为裸机CPU125/RTL_DDR_MODEL窗口，不是完整模型、FreeRTOS、NPU或BOARD。'
        '全量执行必须使用不混叠的DDR地址模型并实际写入全部ZERO。保留两个ext4编译目录'
        '供后续复用，本阶段没有清理这些依赖。\n',encoding='utf-8')


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage',choices=['prepare','build','build_o3','run','archive'])
    p.add_argument('--o3',action='store_true')
    p.add_argument('--case',choices=window.CASES,default='nominal');a=p.parse_args()
    {'prepare':prepare,'build':build,'build_o3':build_o3,'run':lambda:execute(a.case,a.o3),
     'archive':archive}[a.stage]()
