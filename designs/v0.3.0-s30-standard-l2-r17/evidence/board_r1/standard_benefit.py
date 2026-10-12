from pathlib import Path
import shutil,subprocess,json,hashlib,re,statistics
import run_suite as suite
import ddr_boot as host
import serial
p=Path(__file__).parent
b=p/'standard_benefit_build'
b.mkdir(exist_ok=True)
old=Path('E:/PDS_CPU/handoff_20261009/validation/soc_expansion_20261011/C07/benefit_build_r2/l2_benefit.c')
s=old.read_text();s=s[s.index('#include'):]
start=s.index('/* Same bit');end=s.index('#define WORDS')
s=s[:start]+'/* Controlled data reuse test; maintenance outside timing. */\n'+s[end:]
s=s.replace('L2_BENEFIT_V1','L2_STANDARD_BENEFIT_V1')
start=s.index('        if (cold)');end=s.index('        r0 = counter',start)
s=s[:start]+'''        /* Evict L1 with 24KiB: combined data footprint is below 64KiB L2. */
        volatile uint32_t *thrash = (volatile uint32_t *)0x86100000u;
        sum = 0;
        for (i = 0; i < 6144; ++i) sum += thrash[i];
        __asm__ volatile("" :: "r"(sum) : "memory");
        for (i = 0; i < WORDS * 4; i += 32) {
            uintptr_t address = (cold ? 0x86000000u : 0x86180000u) + i;
            __asm__ volatile("csrw 0x3a2,%0\\nfence rw,rw" :: "r"(address) : "memory");
        }
        for (i = 0; i < 4096; ++i) __asm__ volatile("nop");
'''+s[end:]
s=s.replace('    for (sample = 0;', '    for (i = 0; i < 6144; ++i) ((volatile uint32_t *)0x86100000u)[i] = i;\n    for (sample = 0;')
(b/'benefit.c').write_text(s)
inputs=Path('E:/PDS_CPU/handoff_20261009/work/l2_board_validation_20261012/diag_build_aligned')
for f in ['start.S','trap.c','console.c','console.h','memory.c','soc.h','app.ld']:shutil.copy2(inputs/f,b/f)
tc=Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
args=[str(tc/'riscv-none-elf-gcc.exe'),'-march=rv32im_zicsr_zifencei','-mabi=ilp32','-mno-relax','-mno-save-restore','-ffreestanding','-fno-builtin','-fno-pic','-fno-pie','-msmall-data-limit=0','-O2','-Wall','-Wextra','-Werror','-ffunction-sections','-fdata-sections','-nostdlib','-nostartfiles','-nodefaultlibs','-Wl,--gc-sections,--no-relax','-I',str(b),'-T',str(b/'app.ld')]+[str(b/f) for f in ['start.S','trap.c','console.c','memory.c','benefit.c']]+['-lgcc','-o',str(b/'benefit.elf')]
subprocess.run(args,check=True,capture_output=True)
subprocess.run([str(tc/'riscv-none-elf-objcopy.exe'),'-O','binary',str(b/'benefit.elf'),str(b/'benefit.bin')],check=True)
nm=subprocess.check_output([str(tc/'riscv-none-elf-nm.exe'),'-n',str(b/'benefit.elf')],text=True)
symbols={x.split()[2]:int(x.split()[0],16) for x in nm.splitlines() if len(x.split())==3}
blob=(b/'benefit.bin').read_bytes();blob+=bytes((-len(blob))%4)
image=host.make_image(blob,max((symbols['__bss_end']-host.BASE+3)&~3,len(blob)),entry=symbols['_start'])
(b/'BENEFIT_STANDARD.XBI').write_bytes(image)
(b/'BUILD.json').write_text(json.dumps(dict(command=args,image=host.parse_image(image),hashes={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in b.iterdir() if f.is_file()}),indent=2))
results=[]
with suite.board_access_guard.exclusive():
 port=serial.Serial(port=None,baudrate=921600,timeout=.02,write_timeout=5);port.dtr=False;port.rts=False;port.port='COM7'
 with port:
  for rep in range(3):
   suite.restore(port,b/f'boot_{rep}.uart')
   host.transact(port,host.frame(1,payload=image[:32]))
   for off in range(0,len(image)-32,1024):host.transact(port,host.frame(2,off,image[32+off:32+off+1024]))
   host.transact(port,host.frame(3,len(image)-32),timeout=60,retries=1)
   data=suite.receive(port,b'L2_BENEFIT_PASS',120,b/f'repeat_{rep}.uart').decode()
   rows=[dict(index=int(a,16),cold=int(c,16),cycles=int(d,16),retired=int(e,16),checksum=f) for a,c,d,e,f in re.findall(r'index=(\w+) cold=(\w+) cycles=(\w+) retired_bracket=(\w+) checksum=(\w+)',data)]
   assert len(rows)==8
   cold=statistics.median(x['cycles'] for x in rows if x['cold']);warm=statistics.median(x['cycles'] for x in rows if not x['cold'])
   results.append(dict(repetition=rep,samples=rows,cold_median=cold,warm_median=warm,speedup=cold/warm))
   (b/'RESULT.json').write_text(json.dumps(dict(passed=True,repetitions=results),indent=2))
print('STANDARD_BENEFIT_PASS',json.dumps(results),flush=True)
