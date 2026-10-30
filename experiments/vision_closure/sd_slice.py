"""Real FreeRTOS/FatFs SD slice -> native prefix; never full-model SD proof."""
import argparse
import shutil
import subprocess
from pathlib import Path
import run as c
import cpu

OUT = c.OUT / 'sd_native_r1'
OBJ = '/tmp/c10-closure-sd-native-r1-obj'
SLICE = c.BASE.parent / 'deployment_r1/fatfs_actual_op0_r2'


def prepare():
    c.verify()
    if c.read(c.EVIDENCE / 'CPU_QUALIFICATION.json')['counters']['ops'] != 74:
        raise RuntimeError('real CPU native qualification missing')
    # Discover only the already-qualified slice. Never regenerate a model image.
    global SLICE
    if not (SLICE / 'expected.bin').exists():
        SLICE = SLICE.with_name('fatfs_actual_op0_r1')
    frozen = c.read(c.REPO / 'evidence/C10_FATFS_ACTUAL_OP0_20261030/RESULT.json')
    if 'PASS' not in frozen['status']:
        raise RuntimeError('qualified FatFs slice missing')
    OUT.mkdir(exist_ok=False)
    src = OUT / 'source'
    src.mkdir()
    meta = c.read(cpu.OUT / 'PREPARED.json')
    for p, digest in meta['source_sha256'].items():
        if c.sha(p) != digest:
            raise RuntimeError('CPU/native source changed')
    sources = [Path(p) for p in meta['source_sha256'] if p.endswith(('.sv', '.v'))]
    top = (cpu.OUT / 'source/vision_native_sim.sv').read_text()
    top = '`timescale 1ns/1ps\n' + top
    top = cpu.replace(top, 'irq_claim,irq_eoi,timer_irq',
        'irq_claim,irq_eoi,timer_irq,output wire[31:0]sd_commands,sd_sectors,sd_starts,sd_dones')
    top = cpu.replace(top, '.SD_DATA_CLK_HZ(50_000_000), .SD_IO_PIPELINE(1)',
        '.SD_DATA_CLK_HZ(6_250_000), .SD_IO_PIPELINE(0)')
    for a, b in [('.sdclk_o()', '.sdclk_o(sd_clk)'), ('.sdcmd_io()', '.sdcmd_io(sd_cmd)'),
                 ('.sddat_io()', '.sddat_io(sd_dat)')]:
        top = cpu.replace(top, a, b)
    top = cpu.replace(top, ' wire nw_req_o;', '''
 tri1 sd_cmd;tri1[3:0]sd_dat;wire sd_clk;
 sd_fatfs_card_model card(.clk(sd_clk),.rst_n(rst_n),.cmd(sd_cmd),.dat(sd_dat),
  .commands(sd_commands),.sectors(sd_sectors));
 reg[31:0]starts=0,dones=0;
 always@(posedge clk)if(!rst_n)begin starts<=0;dones<=0;end else begin
  if(dma_w2_write_start_o)starts<=starts+1;
  if(dma_w2_done_i)dones<=dones+1;
 end
 assign sd_starts=starts,sd_dones=dones;
 wire nw_req_o;''')
    top_path = src / 'vision_native_sim.sv'
    top_path.write_text(top)
    sources = [top_path if p.name == top_path.name else p for p in sources]
    card = SLICE / 'sd_fatfs_card_model.sv'
    shutil.copy2(card, src / card.name)
    sources.append(src / card.name)
    bindings = c.read(c.BASE.parent / 'deployment_r1/sd_weight_operator/PREPARED.json')['rtl_inputs_sha256']
    for name, match in [('AXI2SD_init80.v', 'AXI2SD.v'), ('soc_axi_addr_decoder.v', 'soc_axi_addr_decoder.v'),
                        ('axi32_dma_axis_adapter.v', 'axi32_dma_axis_adapter.v')]:
        origin = next(Path(p) for p in bindings if Path(p).name == name)
        if c.sha(origin) != bindings[str(origin)]:
            raise RuntimeError('qualified SD binding changed')
        if sum(p.name == match for p in sources) != 1:
            raise RuntimeError('SD source binding ambiguous: ' + match)
        sources = [origin if p.name == match else p for p in sources]
    for name in ['expected.bin', 'card_slots.memh', 'slice_config.h']:
        shutil.copy2(SLICE / name, OUT / name)
    firmware = OUT / 'firmware'
    firmware.mkdir()
    service = (c.OUT / 'firmware_r1/npu_service.c').read_text()
    service = cpu.replace(service, '#include "c10_payload.h"', '#include "c10_payload.h"\n#include "ff.h"\n#include "slice_config.h"')
    a = service.index('void soc_npu_load_payload(void)')
    b = service.index('\nint soc_npu_execute(', a)
    service = service[:a] + '''void soc_npu_load_payload(void)
{
    static FATFS slice_fs;
    const struct c10_payload_segment segments[] = {{1024u,C10_PAYLOAD_DATA},{512u,C10_PAYLOAD_ZERO}};
    if (execution_started || weights_ready || soc_npu_fault) return;
    npu_write(0x0f0, UINT32_C(0x55000001));
    int error = f_mount(&slice_fs,"0:",1) == FR_OK ?
        c10_payload_load_segments("0:/C10/MODEL.SEG",UINT32_C(0x04000000),1536u,SLICE_CRC,segments,2u) : -99;
    if (error) {
        soc_npu_fault=UINT32_C(0x2110)|(uint32_t)(-error&15);
        soc_npu_payload_state=PAYLOAD_FAILED;
        npu_write(0x0f0, error==C10_PAYLOAD_CRC_ERROR ? UINT32_C(0xbad05506) : UINT32_C(0xbad05505));
        return;
    }
    __asm__ volatile("fence iorw,iorw" ::: "memory");
    weights_ready=1;soc_npu_payload_state=PAYLOAD_READY;
    npu_write(0x0f0, UINT32_C(0x55000003));
}
''' + service[b:]
    (firmware / 'npu_service.c').write_text(service)
    build = (c.OUT / 'firmware_r1/build.sh').read_text()
    build = cpu.replace(build, cpu.wsl(c.OUT / 'firmware_r1/npu_service.c'), cpu.wsl(firmware / 'npu_service.c'))
    build = cpu.replace(build, '-I "${SW}" -I "${DEMO}"', '-I "' + cpu.wsl(OUT) + '" -I "${SW}" -I "${DEMO}"')
    (firmware / 'build.sh').write_bytes(build.replace('\r\n', '\n').encode())
    host = (cpu.OUT / 'source/cpu_compare.cpp').read_text()
    host = cpu.replace(host, 'unsigned submits=0,cpu_reports=0;', 'unsigned submits=0,cpu_reports=0,slice_writes=0,slice_reads=0;bool slice_ready=false,corrupted=false;std::vector<uint8_t>expected;')
    host = cpu.replace(host, 'bool rvalid=false,bvalid=false;', 'bool rvalid=false,bvalid=false;')
    host = cpu.replace(host, 'if(!prechecked){bool tile=', '''if(a>=0x4000000&&a<0x4000600){
    check(!slice_ready&&p[i]==expected.at(a-0x4000000),"SD/ZERO byte mismatch");
    mem[a]=p[i];valid[a/16]=1;++slice_writes;
    if(fault==2&&a==0x4000400){mem[a]^=1;corrupted=true;}
    continue;
   }
   if(!prechecked){bool tile=''')
    host = cpu.replace(host, 'bresponse=fault==2?2:0;', 'bresponse=fault==1&&wa>=0x4000000&&wa<=0x4000600?2:0;')
    host = cpu.replace(host, 'rresponse=fault==1?2:0;', 'rresponse=0;')
    host = cpu.replace(host, 'if(rvalid&&d.rready){rvalid=false;', 'if(rvalid&&d.rready){if(!rcpu&&ra>=0x4000000&&ra<0x4000600)++slice_reads;rvalid=false;')
    host = cpu.replace(host, 'd.eval();time+=2;', 'd.eval();Verilated::timeInc(2000);time+=2;')
    # Replace only the result policy, preserving all numeric/protocol oracles.
    a = host.index('    if((v&0xfff00000)==0xbad00000){')
    b = host.index('    if((v&0xff000000)==0x91000000){', a)
    host = host[:a] + '''    if(v==0x55000003){
     check(!fault&&slice_writes==1536&&slice_reads>=48,"CPU slice CRC transaction coverage");
     check(!std::memcmp(mem.data()+0x4000000,expected.data(),1536),"slice final bytes");
     check(d.sd_commands>0&&d.sd_sectors>=2&&d.sd_starts>0&&d.sd_starts==d.sd_dones&&aw==br,"SD/B drain before start");
     slice_ready=true;
    }
    if((v&0xfff00000)==0xbad00000){
     check(fault&&completed==0&&!slice_ready,"unexpected firmware failure");
     check((fault==1&&v==0xbad05505&&br>0)||(fault==2&&v==0xbad05506&&corrupted&&slice_reads>=48),"wrong negative root cause");
     std::cout<<"CLOSURE_SD_NATIVE_FAULT_PASS mode="<<fault<<" marker="<<std::hex<<v<<std::dec<<" completed=0 AR="<<ar<<" AW="<<aw<<" B="<<br<<" SD_commands="<<d.sd_commands<<" sectors="<<d.sd_sectors<<std::endl;done=true;
    }
    if(v==0x91000000){
     check(!fault&&slice_ready&&completed==2&&irq_acks>0&&ticks>0,"native prefix lifecycle incomplete");
     check(aw==br&&!bpending&&!wactive,"native prefix write drain");
     std::cout<<"CLOSURE_SD_NATIVE_PREFIX_PASS ops=2 CPU_cycles="<<ui<<" NPU_cycles="<<npu<<" RAW_words="<<observed<<" MAC="<<products
      <<" slice_bytes="<<slice_writes<<" CRC_AR_beats="<<slice_reads<<" AR="<<ar<<" AW="<<aw<<" B="<<br<<" SD_commands="<<d.sd_commands<<" sectors="<<d.sd_sectors<<" DMA="<<d.sd_starts<<"/"<<d.sd_dones<<" IRQ_EOI="<<irq_acks<<" timer="<<ticks<<std::endl;done=true;
    }
''' + host[b:]
    host = cpu.replace(host, 'Bench b(std::stoul(argv[3]));auto app=', 'Verilated::commandArgs(argc,argv);Bench b(std::stoul(argv[3]));b.expected=load("expected.bin");check(b.expected.size()==1536,"slice size");auto app=')
    host = cpu.replace(host, 'b.init(argv[1],argv[2]);b.run(argv[1]);', 'b.init(argv[1],argv[2]);std::memset(b.mem.data()+0x4000000,0xa5,1536);std::memset(b.valid.data()+0x4000000/16,0,1536/16);b.run(argv[1]);')
    cpp = src / 'sd_compare.cpp'
    cpp.write_text(host)
    (OUT / 'sources.f').write_text('\n'.join(cpu.wsl(p) for p in sources) + '\n')
    c.write(OUT / 'PREPARED.json', {'status':'PREPARED_NOT_RUN',
        'inputs':{str(p):c.sha(p) for p in sources+[cpp,firmware/'npu_service.c',firmware/'build.sh',OUT/'expected.bin',OUT/'card_slots.memh',OUT/'slice_config.h']},
        'firmware':str(firmware/'image/freertos_demo.app.bin'), 'slice_source':str(SLICE),
        'scope':'REAL_CPU_FREERTOS_FATFS_SD_PINS_SHARED_DMA_DDR_MODEL_1536B_SLICE_NATIVE_OP0_OP1; other model/Bias/Camera SIM_ONLY, no full-model SD or BOARD',
        'protocol':'fragmented FAT16 clusters4->6,1024 DATA+512 explicit ZERO,uncached CRC,delayed B and AXI backpressure; native endpoint unchanged'})
    print('SD_NATIVE_PREPARED_NOT_PASS')


def recover_timing():
    from implementation import no_other_heavy
    no_other_heavy()
    original = c.read(c.EVIDENCE / 'SD_NATIVE_MODE0.json')
    if original['exit_code'] != 6 or 'Missed a time slot' not in (OUT/'mode0/execute.log').read_text(errors='replace'):
        raise RuntimeError('recovery requires the recorded missed-event failure')
    for path, digest in c.read(OUT/'PREPARED.json')['inputs'].items():
        if c.sha(path) != digest:
            raise RuntimeError('first failure input mutated')
    folder = OUT/'timing_r2'
    folder.mkdir(exist_ok=False)
    host = (OUT/'source/sd_compare.cpp').read_text()
    host = cpu.replace(host, 'd.eval();Verilated::timeInc(2000);time+=2;', '''d.eval();
  // Preserve exact delayed SD-pin events between the unchanged CPU clock steps.
  uint64_t target=Verilated::time()+2000;
  while(d.eventsPending()&&d.nextTimeSlot()<target){
   check(d.nextTimeSlot()>=Verilated::time(),"past timed event");
   Verilated::timeInc(d.nextTimeSlot()-Verilated::time());d.eval();
  }
  Verilated::timeInc(target-Verilated::time());time+=2;''')
    source = folder/'sd_compare.cpp'
    source.write_text(host)
    command = ['wsl','-d','Ubuntu-A','--','g++','-std=c++20','-O2','-fcoroutines',
        '-I'+OBJ,'-I/usr/share/verilator/include','-I/usr/share/verilator/include/vltstd',
        cpu.wsl(source),OBJ+'/Vvision_native_sim__ALL.a',OBJ+'/verilated.o',
        OBJ+'/verilated_timing.o',OBJ+'/verilated_threads.o','-pthread','-latomic','-o',OBJ+'/sim_timing_r2']
    result = c.step(folder,'link',command,90)
    c.write(folder/'RECOVERY.json',{'status':'BUILT_NOT_PASS' if result['exit_code']==0 else 'FAIL_BUILD',
        'first_failure_sha256':c.sha(c.EVIDENCE/'SD_NATIVE_MODE0.json'),
        'source':str(source),'source_sha256':c.sha(source),
        'rtl_archive_sha256':subprocess.check_output(['wsl','-d','Ubuntu-A','--','sha256sum',OBJ+'/Vvision_native_sim__ALL.a'],stderr=subprocess.PIPE).decode().split()[0],
        'change':'Host evaluates each pending delayed pin event; CPU125/NPU50 edge schedule and all oracles unchanged',
        'link':result})
    if result['exit_code']:
        raise RuntimeError('timing recovery link failed')


def run(stage, mode, recovered=False):
    m = c.read(OUT / 'PREPARED.json')
    for p, digest in m['inputs'].items():
        if c.sha(p) != digest:
            raise RuntimeError('prepared SD input changed: ' + p)
    if stage == 'firmware':
        if (OUT / 'firmware.json').exists():
            raise RuntimeError('firmware step already completed')
        result = c.step(OUT, stage, ['wsl','-d','Ubuntu-A','--','env','C10_FIRMWARE_OUT='+cpu.wsl(OUT/'firmware/image'),
            'C10_RUN_MODE=GOLDEN_TEST','C10_SIM_ONLY_PRELOADED=0','bash',cpu.wsl(OUT/'firmware/build.sh')],120)
    elif stage == 'build':
        from implementation import no_other_heavy
        no_other_heavy()
        if (OUT / 'build.json').exists():
            raise RuntimeError('build step already completed; preserve first result')
        old = c.read(cpu.OUT / 'build.json')['command']
        inc = [p for p in old if p.startswith('+incdir+')]
        if len(inc)!=2:
            raise RuntimeError('qualified include contract changed')
        sources = [p for p in m['inputs'] if p.endswith(('.v','.sv'))]
        result = c.step(OUT,stage,['wsl','-d','Ubuntu-A','--cd',cpu.wsl(OUT),'--','verilator','--cc','--exe','--build','--timing','--assert',
            '-DPRINTF_COND=0','-Wno-fatal','--unroll-count','1024','--unroll-stmts','100000','-j','2','--top-module','vision_native_sim',
            '--Mdir',OBJ,'-o','sim','-CFLAGS','-std=c++20 -O2',*inc,*[cpu.wsl(Path(p)) for p in sources],cpu.wsl(OUT/'source/sd_compare.cpp')],420)
    else:
        from implementation import no_other_heavy
        no_other_heavy()
        recovery = c.read(OUT/'timing_r2/RECOVERY.json') if recovered else None
        if recovery and (recovery['status']!='BUILT_NOT_PASS' or c.sha(recovery['source'])!=recovery['source_sha256']):
            raise RuntimeError('unqualified timing recovery input')
        binary=OBJ+('/sim_timing_r2' if recovered else '/sim')
        folder=OUT/('timing_r2' if recovered else '')/('mode%d'%mode)
        folder.mkdir(exist_ok=False)
        for p in (c.BASE/'native_r3').rglob('*.mem'):
            q=folder/p.relative_to(c.BASE/'native_r3');q.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,q)
        for name in ['expected.bin','card_slots.memh']:shutil.copy2(OUT/name,folder/name)
        command=['wsl','-d','Ubuntu-A','--cd',cpu.wsl(folder),'--','timeout','--signal=TERM','--kill-after=5s','480s',binary,
            cpu.wsl(c.BASE.parent/'vision_graph_r1/graph_fixtures_v2'),'/mnt/a/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload',str(mode),cpu.wsl(Path(m['firmware']))]
        result=c.step(folder,'execute',command,500)
        marker='CLOSURE_SD_NATIVE_PREFIX_PASS' if mode==0 else 'CLOSURE_SD_NATIVE_FAULT_PASS'
        log=(folder/'execute.log').read_text(errors='replace')
        result['status']='PASS_SCOPED_SD_NATIVE' if result['exit_code']==0 and marker in log else 'FAIL_SD_NATIVE_FIRST_ROOT_CAUSE_REQUIRED'
        result.update(scope=m['scope'],prepared_sha256=c.sha(OUT/'PREPARED.json'),binary_sha256=subprocess.check_output(['wsl','-d','Ubuntu-A','--','sha256sum',binary],stderr=subprocess.PIPE).decode().split()[0],firmware_sha256=c.sha(m['firmware']))
        if recovered: result['recovery_sha256']=c.sha(OUT/'timing_r2/RECOVERY.json')
        c.write(c.EVIDENCE/('SD_NATIVE_%sMODE%d.json'%('R2_' if recovered else '',mode)),result)
    print(result,flush=True)
    if result['exit_code'] or result['status'].startswith('FAIL'):
        raise RuntimeError('first SD native failure; no automatic retry')


if __name__ == '__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('stage',choices=['prepare','firmware','build','recover-timing','run'])
    p.add_argument('--mode',type=int,choices=range(3),default=0)
    p.add_argument('--recovered',action='store_true')
    a=p.parse_args()
    if a.stage=='prepare': prepare()
    elif a.stage=='recover-timing': recover_timing()
    else: run(a.stage,a.mode,a.recovered)
