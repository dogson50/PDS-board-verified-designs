from pathlib import Path
import subprocess,json,hashlib,shutil
O=Path(__file__).parent;T=Path('D:/riscv_toolchains/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
for mode in ['performance','validation']:
    D=O/('ddr_'+mode)
    (D/'launch.S').write_text('''.section .text.start,"ax",@progbits
.option norvc
.globl _start
_start:
    li sp, 0xff00
    csrw mie, zero
    li t0, 8
    csrc mstatus, t0
    la t0, trap
    csrw mtvec, t0
    la t0, image
    la t1, image_end
    li t2, 0x84000000
copy:
    bgeu t0, t1, copied
    lw t3, 0(t0)
    sw t3, 0(t2)
    addi t0, t0, 4
    addi t2, t2, 4
    j copy
copied:
    fence rw,rw
    fence.i
    li t0, 0x84000000
    jr t0
trap:
    li t0,0x10000000
wait:
    lw t1,4(t0)
    andi t1,t1,1
    bnez t1,wait
    li t1,33
    sw t1,0(t0)
    j wait
.section .rodata,"a",@progbits
.balign 4
image:
    .incbin "coremark.bin"
    .balign 4
image_end:
''')
    (D/'launch.ld').write_text('OUTPUT_ARCH(riscv)\nENTRY(_start)\nSECTIONS { . = 0x2000; .text : { *(.text*) } .rodata : { *(.rodata*) } ASSERT(. < 0xee00, "SRAM wrapper overflow") }\n')
    cmd=[str(T/'riscv-none-elf-gcc.exe'),'-march=rv32im_zicsr_zifencei','-mabi=ilp32','-mno-relax','-nostdlib','-nostartfiles','-T','launch.ld','launch.S','-o','launch.elf']
    subprocess.run(cmd,cwd=D,check=True,capture_output=True)
    subprocess.run([str(T/'riscv-none-elf-objcopy.exe'),'-O','binary','launch.elf','launch.bin'],cwd=D,check=True)
    assert (D/'launch.bin').stat().st_size<0xce00
    (D/'LAUNCH_BUILD.json').write_text(json.dumps(dict(command=cmd,source_sha256={n:sha(D/n) for n in ['launch.S','launch.ld','coremark.bin']},binary_sha256=sha(D/'launch.bin'),elf_sha256=sha(D/'launch.elf'),load_address=8192,entry_in_ddr=0x84000000,coherency='CPU stores followed by fence rw,rw and fence.i; same-CPU instruction publication; no external DMA'),indent=2))
    print('WRAPPER',mode,(D/'launch.bin').stat().st_size,flush=True)
