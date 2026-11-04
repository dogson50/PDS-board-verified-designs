"""把 O3 SRAM 加载器和 O3 DDR 应用封装成一个 UART 下载包。

中文说明：包头保存 loader/app 大小、目标地址和两个 CRC。生成后会立即
回读并解析整包，避免把错误的地址、长度或 CRC 带到开发板上。
"""
from pathlib import Path
import argparse
import hashlib
import json
import struct
import subprocess
import zlib

MAGIC=b'XSFWDDR1'
HEADER=struct.Struct('<8sIIIIII')
ADDRESS=0x84300000
MAX_BYTES=0x40000


def parse_bundle(blob):
    # 先检查包头和地址范围，再校验整包长度及两个 CRC，拒绝截断文件。
    if len(blob)<HEADER.size: raise ValueError('DDR bundle header truncated')
    magic,version,loader_bytes,address,app_bytes,loader_crc,app_crc=HEADER.unpack_from(blob)
    if magic!=MAGIC or version!=1: raise ValueError('Unknown DDR firmware bundle')
    if address!=ADDRESS or not 0<loader_bytes<=0xdc00 or not 0<app_bytes<=MAX_BYTES:
        raise ValueError('DDR bundle exceeds reserved memory')
    if len(blob)!=HEADER.size+loader_bytes+app_bytes: raise ValueError('DDR bundle size mismatch')
    loader=blob[HEADER.size:HEADER.size+loader_bytes]; application=blob[HEADER.size+loader_bytes:]
    if zlib.crc32(loader)!=loader_crc or zlib.crc32(application)!=app_crc:
        raise ValueError('DDR bundle CRC mismatch')
    return loader,address,application


def main():
    ap=argparse.ArgumentParser(); ap.add_argument('build',type=Path); ap.add_argument('toolchain',type=Path)
    a=ap.parse_args(); build=a.build.resolve(); root=Path(__file__).resolve().parents[1]
    startup=root/'software/freertos_demo/startup'
    raw=(build/'freertos_demo.app.bin').read_bytes()
    assert 0<len(raw)<=MAX_BYTES
    elf=(build/'freertos_demo.elf').read_bytes()
    assert elf[:6]==b'\x7fELF\x01\x01' and struct.unpack_from('<I',elf,24)[0]==ADDRESS
    (build/'ddr_image.h').write_text('#include <stdint.h>\n'
        '#define APP_IMAGE_ADDRESS UINT32_C(0x84300000)\n'
        f'#define APP_IMAGE_BYTES {len(raw)}u\n'
        f'#define APP_IMAGE_CRC32 UINT32_C(0x{zlib.crc32(raw):08x})\n')
    gcc=a.toolchain/'riscv-none-elf-gcc.exe'; objcopy=a.toolchain/'riscv-none-elf-objcopy.exe'
    command=[str(gcc),'-march=rv32im_zicsr_zifencei','-mabi=ilp32','-O3','-mno-relax',
        '-msmall-data-limit=0','-ffreestanding','-fno-builtin','-fno-pic','-fno-pie',
        '-fno-stack-protector','-nostdlib','-nostartfiles','-nodefaultlibs',
        '-I',str(build),'-T',str(startup/'ddr_loader.ld'),
        '-Wl,--no-relax,--build-id=none,-Map='+str(build/'ddr_loader.map'),
        str(startup/'ddr_entry.S'),str(startup/'ddr_loader.c'),'-o',str(build/'ddr_loader.elf')]
    p=subprocess.run(command,capture_output=True,text=True,timeout=60)
    (build/'ddr_loader_compile.log').write_text(p.stdout+p.stderr)
    assert p.returncode==0,p.stdout+p.stderr
    subprocess.run([str(objcopy),'-O','binary',str(build/'ddr_loader.elf'),str(build/'ddr_loader.bin')],check=True,timeout=30)
    loader=(build/'ddr_loader.bin').read_bytes()
    assert 0<len(loader)<=0xdc00
    bundle=HEADER.pack(MAGIC,1,len(loader),ADDRESS,len(raw),zlib.crc32(loader),zlib.crc32(raw))+loader+raw
    assert parse_bundle(bundle)==(loader,ADDRESS,raw)
    (build/'freertos_demo.bin').write_bytes(bundle)
    sha=lambda value:hashlib.sha256(value).hexdigest()
    result=dict(format='XSFWDDR1 staged UART bundle',load_address='0x00002000',app_address='0x84300000',
        app_limit='0x84340000',app_bytes=len(raw),loader_bytes=len(loader),download_bytes=len(bundle),
        app_crc32=f'{zlib.crc32(raw):08x}',app_sha256=sha(raw),loader_sha256=sha(loader),
        binary_sha256=sha(bundle),all_compilation_O3=True,round_trip_pass=True,command=command)
    (build/'DDR_PACKAGE_RESULT.json').write_text(json.dumps(result,indent=2))
    print(f'O3 DDR application {len(raw)} bytes; O3 SRAM loader {len(loader)} bytes; single UART bundle {len(bundle)} bytes')


if __name__=='__main__': main()
