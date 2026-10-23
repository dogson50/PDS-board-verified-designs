"""Build isolated compiler/instruction-memory controls without editing releases."""
from pathlib import Path
import hashlib
import json
import shutil
import subprocess
import sys

R = Path(__file__).resolve().parents[1]
UP = R.parent / 'd750_upstream/designs/v0.4.0-d750-d715-cpu170/evidence/board'
OUT = Path(sys.argv[1]).resolve()
GCC = Path('D:/riscv_toolchains/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
canonical = json.loads((R / 'software/freertos_demo/benchmark/coremark/CANONICAL_MANIFEST.json').read_text())
entries = []


def run(argv, cwd):
    p = subprocess.run([str(x) for x in argv], cwd=cwd, capture_output=True, text=True, timeout=120)
    assert p.returncode == 0, p.stdout + p.stderr
    return p.stdout + p.stderr


for mode in ('performance', 'validation'):
    src = UP / ('ddr_' + mode)
    target = OUT / ('reference_o3_ddr_' + mode)
    target.mkdir(exist_ok=False)
    for n in ('launch.bin', 'coremark.bin', 'coremark.elf', 'BUILD.json'):
        shutil.copy2(src / n, target / n)
    old = json.loads((target / 'BUILD.json').read_text())
    assert old['binary_sha256'] == sha(target / 'coremark.bin')
    entries.append(dict(id=target.name, mode=mode, optimization='O3_inline_unroll',
        instruction_memory='private_cached_DDR', data_memory='private_cached_DDR',
        exact_parent_binary=True, binary=target.joinpath('launch.bin').relative_to(R).as_posix(),
        binary_sha256=sha(target / 'launch.bin'), source_binary_sha256=sha(target / 'coremark.bin')))

startup = '''.section .text.start,"ax",@progbits
.option norvc
.globl _start
_start:
    la sp,__stack_top
    csrw mie,zero
    li t0,8
    csrc mstatus,t0
    la t0,.Ltrap
    csrw mtvec,t0
    la t0,__data_load
    la t1,__data_start
    la t2,__data_end
.Ldata:
    bgeu t1,t2,.Lbss_init
    lw t3,0(t0)
    sw t3,0(t1)
    addi t0,t0,4
    addi t1,t1,4
    j .Ldata
.Lbss_init:
    la t0,__bss_start
    la t1,__bss_end
.Lbss:
    bgeu t0,t1,.Lmain
    sw zero,0(t0)
    addi t0,t0,4
    j .Lbss
.Lmain:
    call main
.Lhalt:
    j .Lhalt
.Ltrap:
    li sp,0xff00
    call boot_trap
    j .Lhalt
'''
sources = ['start.S', 'trap.c', 'console.c', 'memory.c', 'core_list_join.c', 'core_main.c',
           'core_matrix.c', 'core_state.c', 'core_util.c', 'core_portme.c', 'ee_printf.c']
for opt, location in (('o3', 'ddr'), ('os', 'ddr'), ('o3', 'boot'), ('os', 'boot')):
    target = OUT / f'control_{opt}_{location}_performance'
    target.mkdir(exist_ok=False)
    for f in (UP / 'firmware/ddr_performance').iterdir():
        if f.suffix in ('.c', '.h'):
            shutil.copy2(f, target / f.name)
    for name, digest in canonical['files'].items():
        # Use the exact algorithm bytes used by the GUI. Git's Windows checkout
        # can change line endings in the copied parent's canonical sources.
        shutil.copy2(R / 'software/freertos_demo/benchmark/coremark' / name, target / name)
        assert sha(target / name) == digest, name
    (target / 'start.S').write_text(startup)
    origin = '0x84000000' if location == 'ddr' else '0x2000'
    (target / 'link.ld').write_text('''OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
    CODE (rx) : ORIGIN = ''' + origin + ''', LENGTH = 0xe000
    DATA (rw) : ORIGIN = 0x84300000, LENGTH = 0x10000
}
SECTIONS {
    .text : ALIGN(4) { KEEP(*(.text.start)) *(.text .text.*) } > CODE
    .rodata : ALIGN(4) { *(.rodata .rodata.*) } > CODE
    .data : ALIGN(4) {
        __data_start = .; *(.sdata .sdata.*) *(.data .data.*)
        . = ALIGN(4); __data_end = .;
    } > DATA AT> CODE
    __data_load = LOADADDR(.data);
    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .; *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON)
        . = ALIGN(4); __bss_end = .;
    } > DATA
    __stack_top = ORIGIN(DATA) + LENGTH(DATA);
    ASSERT(__bss_end <= __stack_top - 0x4000,"data overlaps stack")
    /DISCARD/ : { *(.comment) *(.eh_frame .eh_frame.*) *(.riscv.attributes) }
}
''')
    flags = ['-O3', '-finline-functions', '-finline-limit=1000', '-funroll-loops', '-funroll-all-loops'] if opt == 'o3' else ['-Os', '-flto']
    profile = ' '.join(flags) + '; code=' + location + '; data=private_cached_DDR; baremetal'
    header = (target / 'core_portme.h').read_text().replace(
        'DDR private code/data; CPU/bus 170MHz; DDR UI 125MHz',
        f'{location} code; private DDR data; CPU 170MHz; baremetal')
    (target / 'core_portme.h').write_text(header)
    argv = [GCC / 'riscv-none-elf-gcc.exe', '-march=rv32im_zicsr_zifencei', '-mabi=ilp32', '-mcmodel=medany',
        *flags, '-ffunction-sections', '-fdata-sections', '-Wl,--gc-sections', '-ffreestanding', '-fno-builtin',
        '-fno-pic', '-fno-pie', '-fno-stack-protector', '-fno-asynchronous-unwind-tables', '-nostdlib',
        '-nostartfiles', '-nodefaultlibs', '-static', '-mno-relax', '-I', target,
        '-DITERATIONS=10000', '-DTOTAL_DATA_SIZE=2000', '-DSTANDALONE=1', '-DPERFORMANCE_RUN=1',
        '-DVALIDATION_RUN=0', '-DFLAGS_STR="' + profile + '"', '-T', target / 'link.ld',
        '-Wl,--no-relax,--build-id=none,-Map=' + str(target / 'coremark.map'),
        *[target / n for n in sources], '-lm', '-lgcc', '-o', target / 'coremark.elf']
    (target / 'compile.log').write_text(run(argv, target))
    run([GCC / 'riscv-none-elf-objcopy.exe', '-O', 'binary', 'coremark.elf', 'coremark.bin'], target)
    if location == 'ddr':
        for n in ('launch.S', 'launch.ld'):
            shutil.copy2(UP / 'firmware/ddr_performance' / n, target / n)
        run([GCC / 'riscv-none-elf-gcc.exe', '-march=rv32im_zicsr_zifencei', '-mabi=ilp32',
             '-nostdlib', '-nostartfiles', '-Wl,--no-relax,--build-id=none', '-T', 'launch.ld',
             'launch.S', '-o', 'launch.elf'], target)
        run([GCC / 'riscv-none-elf-objcopy.exe', '-O', 'binary', 'launch.elf', 'launch.bin'], target)
    else:
        shutil.copy2(target / 'coremark.bin', target / 'launch.bin')
    assert (target / 'launch.bin').stat().st_size <= 0xe000
    entry = dict(id=target.name, mode='performance', optimization=' '.join(flags),
        instruction_memory=location, data_memory='private_cached_DDR_0x84300000',
        exact_parent_binary=False, binary=target.joinpath('launch.bin').relative_to(R).as_posix(),
        binary_sha256=sha(target / 'launch.bin'), source_binary_sha256=sha(target / 'coremark.bin'),
        compiler_sha256=sha(GCC / 'riscv-none-elf-gcc.exe'), command=[str(x) for x in argv],
        source_sha256={p.name:sha(p) for p in target.iterdir() if p.suffix in ('.c','.h','.S','.ld')})
    (target / 'BUILD.json').write_text(json.dumps(entry, indent=2))
    entries.append(entry)
    print(target.name, (target / 'launch.bin').stat().st_size, flush=True)
(OUT / 'CONTROLS.json').write_text(json.dumps(entries, indent=2))
print('CONTROL_BUILDS_PASS; all canonical algorithm hashes match')
