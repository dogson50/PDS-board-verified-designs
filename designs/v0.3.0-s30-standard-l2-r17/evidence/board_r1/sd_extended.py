from pathlib import Path
import shutil,subprocess,json,hashlib
import run_suite as suite
import ddr_boot as host
import serial
p=Path(__file__).parent;b=p/'sd_extended_build';b.mkdir(exist_ok=True)
src=Path('E:/PDS_CPU/handoff_20261009/validation/board_p7f19_20261010/r1/firmware_r3/source')
for f in ['start.S','trap.c','console.c','console.h','memory.c','soc.h','app.ld']:shutil.copy2(p/'standard_benefit_build'/f,b/f)
for f in ['sdio.c','sdio.h']:shutil.copy2(src/'software/drivers'/f,b/f)
s=(src/'board_io_test.c').read_text().replace('0x90020000','0x97020000')
(b/'board_io_test.c').write_text(s)
tc=Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
prior=json.loads((p/'standard_benefit_build/BUILD.json').read_text())['command']
args=prior[:prior.index('-I')]+['-I',str(b),'-T',str(b/'app.ld')]+[str(b/f) for f in ['start.S','trap.c','console.c','memory.c','sdio.c','board_io_test.c']]
images={}
for mode in range(3,7):
 elf=b/f'mode{mode}.elf';binary=b/f'mode{mode}.bin'
 cmd=args+['-DBOARD_MODE='+str(mode),'-lgcc','-o',str(elf)]
 cp=subprocess.run(cmd,capture_output=True,text=True);(b/f'compile{mode}.log').write_text(cp.stdout+cp.stderr);cp.check_returncode()
 subprocess.run([str(tc/'riscv-none-elf-objcopy.exe'),'-O','binary',str(elf),str(binary)],check=True)
 nm=subprocess.check_output([str(tc/'riscv-none-elf-nm.exe'),'-n',str(elf)],text=True)
 syms={x.split()[2]:int(x.split()[0],16) for x in nm.splitlines() if len(x.split())==3}
 blob=binary.read_bytes();blob+=bytes((-len(blob))%4)
 images[mode]=host.make_image(blob,max(len(blob),(syms['__bss_end']-host.BASE+3)&~3),entry=syms['_start'])
 (b/f'mode{mode}.XBI').write_bytes(images[mode])
(b/'BUILD.json').write_text(json.dumps(dict(base_command=args,hashes={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in b.iterdir() if f.is_file()}),indent=2))
results=[]
with suite.board_access_guard.exclusive():
 port=serial.Serial(port=None,baudrate=921600,timeout=.02,write_timeout=5);port.dtr=False;port.rts=False;port.port='COM7'
 with port:
  for rep in range(3):
   for mode,image in images.items():
    suite.restore(port,b/f'boot_{rep}_{mode}.uart')
    host.transact(port,host.frame(1,payload=image[:32]))
    for off in range(0,len(image)-32,1024):host.transact(port,host.frame(2,off,image[32+off:32+off+1024]))
    host.transact(port,host.frame(3,len(image)-32),timeout=60,retries=1)
    marker=f'BOARD_TEST_PASS mode={mode:08x}'.encode()
    data=suite.receive(port,marker,120,b/f'repeat_{rep}_{mode}.uart')
    assert b'SD_INIT_PASS' in data
    assert (b'SD_FIFO_READ_PASS' if mode==3 else b'SD_DMA_COMPARE_PASS') in data
    results.append(dict(repetition=rep,mode=mode,passed=True))
    (b/'RESULT.json').write_text(json.dumps(dict(passed=len(results)==12,tests=results),indent=2))
print('SD_EXTENDED_PASS',flush=True)
