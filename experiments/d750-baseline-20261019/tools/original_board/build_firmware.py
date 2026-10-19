from pathlib import Path
import json, shutil, subprocess, hashlib
import ddr_boot
O=Path(__file__).parent
R=Path('E:/PDS_test_project/upstream/designs/v0.4.0-c09-cache-regions-npu-optional/evidence/coremark_long')
TC=Path('D:/riscv_toolchains/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
dump=lambda p,x:p.write_text(json.dumps(x,indent=2)+'\n')
canonical=['core_main.c','core_list_join.c','core_matrix.c','core_state.c','core_util.c','coremark.h']
records=[]
for mode in ['performance','validation']:
    src=R/('ddr_'+mode);dst=O/('ddr_'+mode);dst.mkdir(exist_ok=True)
    original=json.loads((src/'BUILD.json').read_text())
    for f in src.iterdir():
        if f.suffix in ['.c','.h','.S','.ld']:shutil.copy2(f,dst/f.name)
    for name in canonical:assert sha(dst/name)==original['source_sha256'][name],name
    port=dst/'core_portme.c';t=port.read_text();assert t.count('200000000')==1
    port.write_text(t.replace('200000000','170000000').replace('nominal_cpu_hz=0bebc200','nominal_cpu_hz=0a21fe80'))
    header=dst/'core_portme.h'
    header.write_text(header.read_text().replace('DDR private code/data; native UI 125:200; L1/L2 1:1; write-back','DDR private code/data; CPU/bus 170MHz; DDR UI 125MHz'))
    old=r'D:\PDS_builds\C09_NPU_OPTIONAL_20261013\coremark_long_r3\ddr_'+mode
    cmd=[x.replace(old,str(dst)) for x in original['command']];cmd[0]=str(TC/'riscv-none-elf-gcc.exe')
    assert all('coremark_long_r3' not in a for a in cmd)
    p=subprocess.run(cmd,capture_output=True);(dst/'compile.log').write_bytes(p.stdout+p.stderr);assert p.returncode==0,(p.stdout,p.stderr)
    subprocess.run([str(TC/'riscv-none-elf-objcopy.exe'),'-O','binary',str(dst/'coremark.elf'),str(dst/'coremark.bin')],check=True)
    image=ddr_boot.make_image((dst/'coremark.bin').read_bytes(),0x01000000)
    (dst/'COREMARK.XBI').write_bytes(image)
    rec=dict(mode=mode,iterations=10000,nominal_cpu_hz=170000000,upstream=original['upstream'],command=cmd,compiler_sha256=sha(Path(cmd[0])),source_sha256={f.name:sha(f) for f in dst.iterdir() if f.suffix in ['.c','.h','.S','.ld']},binary_sha256=sha(dst/'coremark.bin'),elf_sha256=sha(dst/'coremark.elf'),image_sha256=sha(dst/'COREMARK.XBI'),unmodified_canonical_sources=canonical,timer_bits=64,passed=True)
    dump(dst/'BUILD.json',rec);records.append(rec);print('BUILT',mode,flush=True)
shutil.copy2(R/'native_crc/GOLDEN.json',O/'GOLDEN.json')
dump(O/'BUILD_RESULT.json',dict(passed=True,builds=records))
