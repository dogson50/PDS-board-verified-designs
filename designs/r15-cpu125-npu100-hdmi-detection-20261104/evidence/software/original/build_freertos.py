"""Build an isolated R15 FreeRTOS/NPU image without changing FPGA sources."""
import hashlib
import argparse
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import zlib

ROOT = Path(__file__).resolve().parent
PROJECT = ROOT.parents[2] / 'upstream/designs/v0.6.1-d750-lcd-touch-hdmi-in720p'
DEMO = PROJECT / 'software/freertos_demo'
FATFS = PROJECT / 'software/fatfs_cn'
KERNEL = DEMO / 'FreeRTOS-Kernel'
TOOLS = Path('D:/riscv_toolchains/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
BUILD = ROOT / 'build'
SOURCE = ROOT / 'source'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(command, label):
    result = subprocess.run([str(p) for p in command], capture_output=True, timeout=180)
    (BUILD / (label + '.log')).write_bytes(result.stdout + result.stderr)
    if result.returncode:
        raise RuntimeError((result.stdout + result.stderr).decode(errors='replace'))


def refresh_font():
    path = SOURCE / 'app/ui_font.h'
    prefix = path.read_text(encoding='utf-8').split('typedef struct { uint16_t unicode')[0]
    font = (PROJECT / 'sdcard/xingshu_v2/SYSTEM/FONTS/CHFONT.BIN').read_bytes()
    chars = sorted(set(re.findall('[\u3400-\u9fff]', (SOURCE / 'app/xingshu_ui.c').read_text(encoding='utf-8-sig'))))
    lines = [prefix.rstrip(), 'typedef struct { uint16_t unicode, gb2312, fallback; } ui_glyph_t;',
             'static const ui_glyph_t ui_glyphs[] = {']
    rows = []
    for i, char in enumerate(chars):
        lead, trail = char.encode('gb2312')
        offset = 64 + ((lead - 0xa1) * 94 + trail - 0xa1) * 32
        glyph = font[offset:offset + 32]
        assert len(glyph) == 32 and any(glyph), char
        rows.append(glyph)
        lines.append(f' {{0x{ord(char):04x},0x{lead:02x}{trail:02x},{i}}},')
    lines += ['};', 'static const uint8_t ui_fallback[][32] = {']
    lines += [' {' + ','.join(f'0x{v:02x}' for v in row) + '},' for row in rows]
    lines += ['};', '#define UI_GLYPH_COUNT (sizeof(ui_glyphs)/sizeof(ui_glyphs[0]))', '#endif', '']
    path.write_text('\n'.join(lines), encoding='ascii')
    return len(chars)


def main():
    global BUILD
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--label',default='build_r2')
    args=parser.parse_args()
    assert args.label.replace('_','').isalnum()
    BUILD=ROOT/args.label
    BUILD.mkdir(exist_ok=False)
    for folder in ('port', 'include', 'benchmark'):
        if not (SOURCE/folder).exists():
            shutil.copytree(DEMO / folder, SOURCE / folder)
    shutil.copyfile(DEMO / 'linker.ld', SOURCE / 'linker.ld')
    glyphs = refresh_font()
    gcc = TOOLS / 'riscv-none-elf-gcc.exe'
    objcopy = TOOLS / 'riscv-none-elf-objcopy.exe'
    includes = [SOURCE, SOURCE / 'app', SOURCE / 'include', SOURCE / 'benchmark',
                SOURCE / 'benchmark/coremark', FATFS / 'drivers', FATFS / 'include',
                FATFS / 'fs/fatfs', SOURCE / 'port', KERNEL / 'include',
                KERNEL / 'portable/GCC/RISC-V']
    common = ['-march=rv32im_zicsr_zifencei', '-mabi=ilp32', '-mno-relax',
              '-mno-save-restore', '-ffreestanding', '-fno-builtin', '-fno-pic',
              '-fno-pie', '-msmall-data-limit=0', '-O3', '-g', '-Wall', '-Wextra',
              '-ffunction-sections', '-fdata-sections', '-fno-common',
              '-nostdlib', '-nostartfiles', '-nodefaultlibs',
              '-include', str(SOURCE / 'FreeRTOSConfig.h'),
              '-DITERATIONS=0', '-DTOTAL_DATA_SIZE=2000']
    for folder in includes:
        common += ['-I', str(folder)]
    canonical = json.loads((SOURCE / 'benchmark/coremark/CANONICAL_MANIFEST.json').read_text())
    for name, digest in canonical['files'].items():
        assert sha(SOURCE / 'benchmark/coremark' / name) == digest, name
    benchmarks = [SOURCE / 'benchmark' / name for name in
                  ('core_main_entry.c', 'core_portme.c', 'ee_printf.c')]
    benchmarks += [SOURCE / 'benchmark/coremark' / name for name in
                   ('core_list_join.c', 'core_matrix.c', 'core_state.c', 'core_util.c')]
    objects = []
    for source in benchmarks:
        target = BUILD / (source.stem + '.o')
        run([gcc, *common, '-fno-lto', '-finline-functions', '-finline-limit=1000',
             '-funroll-loops', '-funroll-all-loops', '-c', source, '-o', target], source.stem)
        objects.append(target)
    app_sources = [SOURCE / 'app' / name for name in
                   ('main.c', 'console.c', 'gt911.c', 'lcd_service.c', 'storage_service.c',
                    'xingshu_ui.c', 'benchmark_service.c', 'sd_model.c', 'npu_service.c', 'detection_labels.c')]
    sources = [SOURCE / 'startup/start.S', *app_sources, FATFS / 'drivers/sdio.c',
               FATFS / 'runtime/memory.c', FATFS / 'fs/fatfs/diskio.c',
               FATFS / 'fs/fatfs/ff.c', FATFS / 'fs/fatfs/ffsystem.c',
               KERNEL / 'tasks.c', KERNEL / 'list.c', SOURCE / 'port/port.c', SOURCE / 'port/portASM.S']
    elf = BUILD / 'FREERTOS.ELF'
    application = BUILD / 'FREERTOS.APP'
    run([gcc, *common, '-flto', '-T', SOURCE / 'linker.ld',
         '-Wl,--gc-sections,--no-relax,--build-id=none,-Map=' + str(BUILD / 'FREERTOS.map'),
         *sources, *objects, '-lgcc', '-o', elf], 'application_compile')
    run([objcopy, '-O', 'binary', elf, application], 'application_objcopy')
    raw = application.read_bytes()
    assert 0 < len(raw) <= 0x40000
    assert struct.unpack_from('<I', elf.read_bytes(), 24)[0] == 0x84300000
    (BUILD / 'ddr_image.h').write_text('#include <stdint.h>\n'
        '#define APP_IMAGE_ADDRESS UINT32_C(0x84300000)\n'
        f'#define APP_IMAGE_BYTES {len(raw)}u\n'
        f'#define APP_IMAGE_CRC32 UINT32_C(0x{zlib.crc32(raw):08x})\n', encoding='ascii')
    run([gcc, '-march=rv32im_zicsr_zifencei', '-mabi=ilp32', '-O3', '-mno-relax',
         '-msmall-data-limit=0', '-ffreestanding', '-fno-builtin', '-fno-pic', '-fno-pie',
         '-fno-stack-protector', '-nostdlib', '-nostartfiles', '-nodefaultlibs',
         '-I', BUILD, '-T', SOURCE / 'startup/ddr_loader.ld',
         '-Wl,--no-relax,--build-id=none,-Map=' + str(BUILD / 'ddr_loader.map'),
         SOURCE / 'startup/ddr_entry.S', SOURCE / 'startup/ddr_loader.c',
         '-o', BUILD / 'ddr_loader.elf'], 'loader_compile')
    run([objcopy, '-O', 'binary', BUILD / 'ddr_loader.elf', BUILD / 'ddr_loader.bin'], 'loader_objcopy')
    loader = (BUILD / 'ddr_loader.bin').read_bytes()
    assert 0 < len(loader) <= 0xdc00
    bundle = struct.pack('<8s6I', b'XSFWDDR1', 1, len(loader), 0x84300000,
                         len(raw), zlib.crc32(loader), zlib.crc32(raw)) + loader + raw
    binary = BUILD / 'FREERTOS.BIN'
    binary.write_bytes(bundle)
    # Verify using the unchanged downloader's real bundle parser.
    import importlib.util
    spec = importlib.util.spec_from_file_location('original_package', PROJECT / 'tools/package_firmware.py')
    package = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(package)
    assert package.parse_bundle(binary.read_bytes()) == (loader, 0x84300000, raw)
    identity_sources = set(sources + benchmarks)
    identity_sources.update(p for p in SOURCE.rglob('*') if p.is_file())
    identity_sources.update(p for p in (FATFS / 'fs/fatfs').glob('*.h'))
    record = dict(status='COMPILED_LOCAL_VERIFICATION_PENDING', cpu_hz=125000000, npu_hz=100000000,
                  fpga_rtl_changed=False, bitstream_changed=False, board_verified=False,
                  image_format='XSFWDDR1 staged UART bundle, not an SD autoboot image',
                  entry='0x84300000', load_address='0x2000', application_bytes=len(raw),
                  loader_bytes=len(loader), bundle_bytes=len(bundle), glyph_count=glyphs,
                  canonical_coremark_sources_verified=True,
                  sources={str(p): sha(p) for p in sorted(identity_sources)},
                  files={p.name: dict(bytes=p.stat().st_size, sha256=sha(p))
                         for p in (elf, application, binary)},
                  bitstream_sha256='e150dc5b194721b997bbab0928aa8b5768a215725f185b2727ed959d9d293d36',
                  limitations=['SD DMA and numeric inference remain to be validated on the board',
                               'E2E ends at overlay MMIO commit, before display scanout',
                               'COCO80 object detector, not a face-trained model'])
    (ROOT / 'FIRMWARE_RESULT.json').write_text(json.dumps(record, indent=2) + '\n', encoding='ascii')
    print(json.dumps({k: record[k] for k in ('status', 'application_bytes', 'loader_bytes',
                                          'bundle_bytes', 'glyph_count')}, indent=2))


if __name__ == '__main__':
    main()
