"""Directed tests against the actual D750 CPU/storage and migrated endpoints."""
from pathlib import Path
import hashlib,json,re,subprocess,sys,time
ROOT=Path(__file__).resolve().parents[1];P=ROOT/'project';S=P/'snapshot/source';T=ROOT/'tests'
out=ROOT/'evidence'/sys.argv[1];out.mkdir(exist_ok=False)
soc=S/'soc';old=ROOT.parent/'tests/soc_irq_controller'
iv='C:/iverilog/bin/iverilog.exe';vvp='C:/iverilog/bin/vvp.exe'
gcc=Path('D:/riscv_toolchains/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
def run(command,name,timeout=90):
    started=time.monotonic()
    p=subprocess.run(list(map(str,command)),cwd=out,capture_output=True,text=True,timeout=timeout)
    (out/(name+'.log')).write_text(p.stdout+p.stderr)
    assert p.returncode==0,(name,p.stdout[-2000:],p.stderr[-3000:])
    print(name+': '+p.stdout.strip()[-500:]+' ['+str(round(time.monotonic()-started,2))+'s]',flush=True)
def sim(name,sources,tb,flags=()):
    run([iv,'-g2012',*flags,'-I',soc,'-I',S/'cpu/core','-I',S/'ethernet',
        '-s',name,'-o',out/(name+'.vvp'),*sources,tb],name+'_compile')
    run([vvp,out/(name+'.vvp')],name,timeout=180)
for name,sources in (
    ('tb_soc_irq_controller',[soc/'soc_irq_controller.v']),
    ('tb_soc_irq_controller_priority',[soc/'soc_irq_controller.v']),
    ('tb_touch_irq',[soc/'soc_irq_controller.v',soc/'soc_touch_irq.v'])):
    sim(name,sources,old/(name+'.v'))
sim('tb_machine_timer',[soc/'soc_machine_timer.v'],T/'tb_machine_timer.v')
tb=(old/'tb_touch_irq_mmio.v').read_text().replace('100040','100060')
tb=tb.replace('.clk_i(clk),.rst_i(rst),','.clk_i(clk),.rst_i(rst),.timer_time_i(64\x27d0),')
tb=tb.replace('        read_reg(32\x27h10006034,0);',
    '        read_reg(32\x27h1000400c,32\x27h44324d31);\n        read_reg(32\x27h10007010,32\x27h58544d31);\n        read_reg(32\x27h10006034,0);')
(out/'tb_touch_irq_mmio.v').write_text(tb)
sim('tb_touch_irq_mmio',[soc/'soc_peripheral_subsystem.v',soc/'soc_machine_timer.v',S/'d2el/d2el_l2_maint_csr.sv'],out/'tb_touch_irq_mmio.v',flags=('-i',))
run([gcc/'riscv-none-elf-gcc.exe','-march=rv32im_zicsr','-mabi=ilp32','-nostdlib','-nostartfiles',
    '-mno-relax','-Wl,--no-relax,-Ttext=0x2000',T/'irq_timer_cpu.S','-o',out/'irq_timer_cpu.elf'],'firmware_compile')
run([gcc/'riscv-none-elf-objcopy.exe','-O','binary',out/'irq_timer_cpu.elf',out/'irq_timer_cpu.bin'],'firmware_bin')
blob=(out/'irq_timer_cpu.bin').read_bytes();blob+=bytes(-len(blob)%4)
(out/'irq_timer_cpu.memh').write_text('@00000800\n'+'\n'.join(f'{int.from_bytes(blob[i:i+4],"little"):08x}' for i in range(0,len(blob),4))+'\n')
tb=(old/'tb_touch_irq_cpu.sv').read_text();tb=tb[:tb.index('    initial begin')]
tb=tb.replace('tb_touch_irq_cpu','tb_d750_irq_timer_cpu').replace('touch_irq_cpu.memh','irq_timer_cpu.memh')
tb=tb.replace('.STORAGE_DMA_RESET_SEPARATE(1),','').replace('.storage_dma_rst_i(rst),','')
tb=tb.replace('200000000','170000000').replace('always #2.5','always #2.94117647')
tb+='''
    task uart_byte(input [7:0] data);
        begin
            rx=0;repeat(184)@(negedge clk);
            for(integer i=0;i<8;i=i+1)begin rx=data[i];repeat(184)@(negedge clk);end
            rx=1;repeat(184)@(negedge clk);
        end
    endtask
    initial begin
        repeat(30)@(negedge clk);rst=0;
        wait(dut.u_touch_irq.ready_o);repeat(100)@(negedge clk);touch_pin=0;
        wait(dut.u_irq_controller.active_depth_q!=0);
        wait(dut.u_irq_controller.active_depth_q==0);
        repeat(1500)@(negedge clk);
        if(dut.irq_pending!=0)$fatal(1,"held falling-edge touch retriggered");
        touch_pin=1;repeat(500)@(negedge clk);touch_pin=0;
        repeat(1500)@(negedge clk);uart_byte(8'h63);
    end
    initial begin
        wait(led==8'ha5 || led==8'hee);
        if(led==8'hee)$fatal(1,"D750 CPU trap/register/claim/timer failure");
        repeat(100)@(negedge clk);
        if(dut.irq_pending!=0 || dut.u_irq_controller.active_depth_q!=0)$fatal(1,"IRQ not drained");
        $display("PASS actual D750 Vexii CPU: L2 CSR, LCD MMIO, 2 touch IRQ2, UART IRQ0, >=3 MTIP, claim/EOI/mret");$finish;
    end
    initial begin repeat(200000)@(negedge clk);$fatal(1,"CPU timeout led=%h pending=%h",led,dut.irq_pending);end
endmodule
'''
(out/'tb_d750_irq_timer_cpu.sv').write_text(tb)
# Reuse the local simulator library inventory, pointing every source at the
# D750 child. Unused legacy cores may parse but are not elaborated as the CPU.
files=[]
for line in (ROOT.parent/'iverilog_files.f').read_text().splitlines():
    if not line.strip():continue
    path=Path(line.replace('\\','/').replace(str(ROOT.parent/'lcd_zjy350p20ctg21').replace('\\','/'),P.as_posix()))
    if path.exists():files.append(path)
files += list((S/'d2el').glob('*.v'))+list((S/'d2el').glob('*.sv'))
files += [soc/n for n in ('soc_irq_controller.v','soc_touch_irq.v','soc_machine_timer.v')]
files=list(dict.fromkeys(files))
(out/'CPU_SOURCES.json').write_text(json.dumps({str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in files},indent=2))
sim('tb_d750_irq_timer_cpu',files,out/'tb_d750_irq_timer_cpu.sv')
(out/'RESULT.json').write_text(json.dumps(dict(status='PASS',tests=6,
    actual_cpu='D750 D715-D635 VexiiRiscv',cpu_hz=170000000,
    scopes=['IRQ controller priority/nesting','touch synchronizer','MMIO address collision/byte enables/backpressure',
        'machine timer equality/rollover/rearm/errors','actual CPU LCD/L2 CSR/touch/UART/timer trap return'],
    physical_timing_claimed=False,board_test=False),indent=2))
print('D750_LCD_TOUCH_DIRECTED_PASS',flush=True)
