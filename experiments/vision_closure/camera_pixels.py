"""Qualify only isolated pixel packing, not ownership, RTL DMA or live Camera."""
from pathlib import Path
import run as c
import cpu
import release_candidate as rc


def main():
    folder = rc.OUT / 'camera_pixel_adapter'
    folder.mkdir(exist_ok=False)
    here = Path(__file__).resolve().parent
    files = [here / name for name in ['camera_pixels.c', 'camera_pixels.h', 'test_camera_pixels.c']]
    binary = cpu.wsl(folder / 'test_pixels')
    commands = [
        ('host_build', ['wsl', '-d', 'Ubuntu-A', '--', 'gcc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror',
            '-fsanitize=address,undefined', cpu.wsl(files[0]), cpu.wsl(files[2]), '-o', binary]),
        ('host_test', ['wsl', '-d', 'Ubuntu-A', '--', binary]),
        ('rv32_build', ['wsl', '-d', 'Ubuntu-A', '--', 'riscv64-unknown-elf-gcc', '-march=rv32im_zicsr',
            '-mabi=ilp32', '-ffreestanding', '-O3', '-Wall', '-Wextra', '-Werror', '-c', cpu.wsl(files[0]),
            '-o', cpu.wsl(folder / 'camera_pixels.rv32.o')])]
    steps = []
    for name, command in commands:
        row = c.step(folder, name, command, 30)
        steps.append(row)
        if row['exit_code']:
            raise RuntimeError('pixel adapter qualification failed: ' + name)
    if 'CAMERA_PIXELS_PASS' not in (folder / 'host_test.log').read_text(errors='replace'):
        raise RuntimeError('pixel test completion marker missing')
    record = {'status': 'PASS_HOST_ASAN_UBSAN_PACKING_AND_RV32_OBJECT_ONLY',
        'scope': 'Standalone helper, not linked to RC firmware. No frame lease, DMA, CPU RTL execution, live Camera, NPU or display qualification.',
        'inputs': {str(p): c.sha(p) for p in files}, 'steps': steps,
        'rv32_object_sha256': c.sha(folder / 'camera_pixels.rv32.o'),
        'actual_video_format': 'CAM0 RGB565 big-endian wire -> parser 00RRGGBB -> 32-bit W0 DDR; CPU little-endian memory B,G,R,0.',
        'npu_input_format': 'Packed R,G,B at offset0x02800000; CPU alias0x92800000, DDR-local0x12800000.',
        'full_frame_copy_bytes': {'read': 3686400, 'write': 2764800},
        'performance': '1,612,800 CPU word accesses per full copy; not an AXI count. Real CPU probes subsequently proved L1-cached video reads. Full-frame CPU/DDR performance unmeasured, not a realtime claim.',
        'remaining': ['Atomic completed-video buffer/frame_id lease interface', 'uncached ownership transfer/fence and real CPU copy execution',
            'results frame_id/generation and production OSD commit', 'Camera/HDMI/DDR contention and board qualification']}
    c.write(folder / 'RESULT.json', record)
    c.write(rc.EVIDENCE / 'CAMERA_PIXELS.json', record)
    print(record['status'], flush=True)


if __name__ == '__main__':
    main()
