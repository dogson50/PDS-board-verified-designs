"""Archive an ended full-model experiment without rerunning the workload."""
from pathlib import Path
import re
import shutil
import subprocess

from run_c10_boot_placement import REPO, read, sha, write
import run_c10_full_model_cpu as run


def main():
    meta=run.identity();out=run.OUT;row=read(out/'RESULT.json')
    if (row['status']!='PASS_BAREMETAL_CPU_NATIVE_SD_FULL_MODEL_PARTS_DDR_MODEL' or
        row['exit_code']!=0 or sha(out/'nominal.log')!=row['log_sha256'] or
        read(out/'nominal/metrics.json')!=row['metrics'] or
        (out/'nominal/qualification.done').read_text().strip()!='CPU_SD_FULL_MODEL_PARTS_PASS'):
        raise RuntimeError('full model evidence not complete')
    q=row['metrics']
    if (q['sd_words']!=q['sd_received'] or q['sd_starts']!=q['sd_done'] or
        q['zero_words']!=q['zero_done'] or q['axi_aw']!=q['axi_b'] or
        q['axi_ar']!=q['crc_reads'] or q['verified_bytes']!=72378368 or
        q['sd_words']!=4585728 or q['zero_words']!=13508864 or
        q['crc_reads']!=18094592 or q['phases']!=3):
        raise RuntimeError('coverage totals')
    for p,digest in read(out/'FIRMWARE.json')['sha256'].items():
        if sha(Path(p))!=digest:raise RuntimeError('firmware changed '+p)
    sim_record=read(out/'sim_hash.json')
    if sha(out/'sim_hash.log')!=sim_record['log_sha256']:
        raise RuntimeError('pre-run simulator identity log changed')
    pattern=r'([0-9a-f]{64})\s+('+re.escape(run.OBJ+'/sim')+r')'
    before=re.findall(pattern,(out/'sim_hash.log').read_text(errors='replace'))
    after_text=subprocess.check_output(['wsl','-d','Ubuntu-A','--','sha256sum',run.OBJ+'/sim'],
                encoding='utf-8',errors='replace',stderr=subprocess.STDOUT)
    after=re.findall(pattern,after_text)
    if len(before)!=1 or after!=before:raise RuntimeError('simulator changed since build')
    dest=REPO/'evidence/C10_FULL_MODEL_CPU_SD_20261030';dest.mkdir(exist_ok=False)
    (dest/'.gitattributes').write_text('* -text -whitespace\n')
    for p in out.iterdir():
        if p.suffix in ['.json','.log','.map','.sv','.f','.memh']:
            shutil.copy2(p,dest/p.name)
    for name in ['metrics.json','qualification.done']:shutil.copy2(out/'nominal'/name,dest/name)
    for p in [REPO/'tests/c10_sd_cpu/full_model_main.c',REPO/'tests/tb_c10_full_model_tail.sv',
              REPO/'tools/run_c10_full_model_cpu.py',REPO/'tools/archive_c10_full_model_cpu.py']:
        shutil.copy2(p,dest/p.name)
    failures={}
    for rev,cause in [('r1','TEST_DIAGNOSTIC_PC_HIERARCHY_COMPILE_ERROR_NO_SIMULATION'),
                      ('r2','TEST_SIGNED_32BIT_BUDGET_LITERAL_IMMEDIATE_FAILURE_BEFORE_SD')]:
        source=run.window.EXP/('full_model_cpu_'+rev)
        faildir=dest/rev;faildir.mkdir()
        for p in source.iterdir():
            if p.suffix in ['.json','.log','.map','.sv','.f']:
                shutil.copy2(p,faildir/p.name)
        failures[rev]={'reason':cause,'original':str(source),
                      'sha256':{p.name:sha(p) for p in faildir.iterdir()}}
        if (source/'RUNNING.json').exists():
            shutil.copy2(source/'RUNNING.json',source/'RUNNING_ORIGINAL_STALE.json')
            write(source/'RUNNING.json',{'status':'ENDED_FAIL_NOT_RUNNING',
                  'reason':cause,'result':str(source/'nominal.json')})
    write(dest/'ARCHIVE.json',{'status':row['status'],'scope':meta['scope'],
        'metrics':q,'seconds':row['seconds'],'model':meta['model'],'card':meta['card'],
        'cpu_hz':125000000,'logical_crc32':'ecb31740',
        'partition_crc32':['bf804191','4b2b75e3','12487262'],
        'simulator':{'path':run.OBJ+'/sim','sha256':before[0][0],
                     'pre_run_identity_log_sha256':sim_record['log_sha256'],
                     'post_run_identity_checked':True},
        'sd_data_bytes':18342912,'actual_zero_bytes':54035456,
        'ddr_range':meta['ddr_range'],'cpu_uncached_range':meta['cpu_uncached_range'],
        'negative_scope':'Window/BRESP/ZERO corruption qualifications retained separately; this full-volume run is nominal only.',
        'full_model_freertos_npu':'PENDING','realtime_camera':'PENDING','board':'PENDING',
        'failed_harness_revisions':failures,'external_retained':str(out),
        'sha256':{str(p.relative_to(dest)):sha(p) for p in dest.rglob('*') if p.is_file()}})
    (dest/'SUMMARY_CN.md').write_text(
        '# 完整模型真实CPU/SD/DDR装载\n\n'
        'CPU125执行生产c10_payload分区入口及真实FatFs/SDIO，经SD命令/数据引脚和共享DMA，'
        '按权重、Camera种子、部署空洞顺序展开整个72,378,368B模型。最后一项API兼容名为SCRATCH，'
        '不是graph74实际输出Tensor区。DUT DDR从A5开始，'
        '没有Golden预加载；18,342,912B DATA实际来自SD，54,035,456B ZERO由CPU实际写入。'
        'CPU uncached读回18,094,592word并通过三个分区CRC；全部DDR字节与原始MODEL.BIN'
        '独立逐地址相同，首尾guard保持。无low20-bit地址混叠。\n\n'
        '耗时%.3f秒，CPU周期%d，AXI AW/B/AR=%d/%d/%d。实际SD流数据、687段'
        '目的地址/顺序、B响应后完成、权重不触碰帧区及CRC读取顺序均由断言核对。\n\n'
        '资格仅BAREMETAL_CPU125/RTL_DDR_MODEL全量正常装载。完整FreeRTOS→SD装载→'
        'C10 Full74尚未执行，不能与旧SIM_ONLY Full74拼接为同源PASS，更不是BOARD。'
        'r1诊断层级名编译失败、r2周期上限有符号常量启动前失败均保留；r3修复测试平台，'
        '未修改正式RTL、装载器、输入或Golden。窗口两项负向资格见跨工具加速证据。\n'
        %(row['seconds'],q['cycles'],q['axi_aw'],q['axi_b'],q['axi_ar']),encoding='utf-8')
    print(dest)


if __name__=='__main__':main()
