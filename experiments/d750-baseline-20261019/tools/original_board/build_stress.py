from pathlib import Path
import shutil,subprocess,hashlib,json
O=Path(__file__).parent;D=O/'ddr_stress_r2';D.mkdir(exist_ok=False)
T=Path('D:/riscv_toolchains/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
for name in ['start.S','trap.c','console.c','console.h','soc.h','memory.c','link.ld']:shutil.copy2(O/'clock_probe'/name,D/name)
shutil.copy2(O/'ddr_stress.c',D/'ddr_stress.c')
cmd=[str(T/'riscv-none-elf-gcc.exe'),'-march=rv32im_zicsr_zifencei','-mabi=ilp32','-mcmodel=medany','-O2','-ffreestanding','-fno-builtin','-fno-pic','-fno-pie','-mno-relax','-nostdlib','-nostartfiles','-nodefaultlibs','-I',str(D),'-T',str(D/'link.ld'),*[str(D/n) for n in ['start.S','trap.c','console.c','memory.c','ddr_stress.c']],'-lgcc','-o',str(D/'stress.elf')]
p=subprocess.run(cmd,capture_output=True);(D/'compile.log').write_bytes(p.stdout+p.stderr);assert p.returncode==0,p.stderr
subprocess.run([str(T/'riscv-none-elf-objcopy.exe'),'-O','binary',str(D/'stress.elf'),str(D/'stress.bin')],check=True)
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
(D/'BUILD.json').write_text(json.dumps(dict(command=cmd,source_sha256={f.name:sha(f) for f in D.iterdir() if f.suffix in ['.c','.h','.ld','.S']},binary_sha256=sha(D/'stress.bin'),elf_sha256=sha(D/'stress.elf')),indent=2))
print('DDR_STRESS_BUILT', (D/'stress.bin').stat().st_size)
