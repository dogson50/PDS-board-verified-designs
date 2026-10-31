"""Real RC application-entry CPU pixel copy; reuse compiled RTL, no new model run."""
from pathlib import Path
import shutil
import subprocess
import argparse
import run as c
import cpu
import release_candidate as rc


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--cache-probe', action='store_true')
    parser.add_argument('--evict-probe', action='store_true')
    parser.add_argument('--irq-probe', action='store_true')
    parser.add_argument('--rtos-probe', action='store_true')
    parser.add_argument('--attempt', type=int, default=1)
    args = parser.parse_args()
    if args.irq_probe and args.rtos_probe:
        parser.error('select one interrupt environment')
    args.evict_probe = args.evict_probe or args.irq_probe or args.rtos_probe
    args.cache_probe = args.cache_probe or args.evict_probe
    folder = rc.OUT / 'camera_cpu_copy'
    if args.cache_probe:
        folder = rc.OUT / ('camera_cpu_evict_probe' if args.evict_probe else 'camera_cpu_cache_probe')
        if args.irq_probe:
            folder = rc.OUT / 'camera_cpu_irq_probe'
        if args.rtos_probe:
            folder = rc.OUT / ('camera_rtos_r' + str(args.attempt))
    elif folder.exists():
        if c.read(folder / 'RESULT.json')['status'] != 'FAIL':
            raise RuntimeError('do not repeat successful CPU copy')
        folder = rc.OUT / 'camera_cpu_copy_counts_r2'
    folder.mkdir(exist_ok=False)
    here = Path(__file__).resolve().parent
    files = [here / n for n in ['camera_cpu_start.S', 'camera_cpu_main.c', 'camera_cpu.ld',
        'camera_pixels.c', 'camera_pixels.h', 'camera_cpu_compare.cpp', 'camera_cache.h']]
    fw_sources = [here / n for n in ['camera_cpu_start.S', 'camera_cpu_main.c', 'camera_pixels.c']]
    linker = here / 'camera_cpu.ld'
    rtos_flags = []
    if args.rtos_probe:
        package = c.REPO / 'evidence/c10_firmware_build_20261029_r16/source/software'
        demo = package / 'freertos_demo'
        linker = demo / 'linker.ld'
        fw_sources = [demo / n for n in ['startup/start.S', 'FreeRTOS-Kernel/tasks.c',
            'FreeRTOS-Kernel/list.c', 'port/port.c', 'port/portASM.S']]
        fw_sources += [package / 'fatfs_cn/runtime/memory.c', here / 'camera_rtos_main.c',
                       here / 'camera_cpu_main.c', here / 'camera_pixels.c']
        files += fw_sources + [linker]
        files += [demo / 'FreeRTOSConfig.h']
        for directory in [demo / 'include', demo / 'port', demo / 'FreeRTOS-Kernel/include',
                          demo / 'FreeRTOS-Kernel/portable/GCC/RISC-V']:
            files += list(directory.glob('*.h'))
        rtos_flags = ['-DCAMERA_RTOS_PROBE=1', '-fno-builtin', '-ffunction-sections',
            '-fdata-sections', '-Wl,--gc-sections', '-include', cpu.wsl(demo / 'FreeRTOSConfig.h'),
            '-I/usr/include/newlib']
        for path in [demo, demo / 'include', demo / 'port', demo / 'FreeRTOS-Kernel/include',
                     demo / 'FreeRTOS-Kernel/portable/GCC/RISC-V']:
            rtos_flags += ['-I' + cpu.wsl(path)]
    snapshot = folder / 'source'
    snapshot.mkdir()
    for path in files + [Path(__file__).resolve()]:
        import hashlib
        target = snapshot / (hashlib.sha256(str(path).encode()).hexdigest()[:8] + '_' + path.name)
        if target.exists() and c.sha(target) != c.sha(path):
            raise RuntimeError('ambiguous snapshot basename: ' + path.name)
        shutil.copy2(path, target)
    # The complete RTL archive is read-only and identical to the active joint
    # test. This tiny <1M-cycle unit uses another host adapter and firmware.
    obj = '/tmp/c10-unified-rc1-sd-fifo-r4-obj'
    sd = c.read(rc.OUT / 'sd_full_fifo_r4/PREPARED.json')
    for path, digest in sd['inputs'].items():
        if c.sha(path) != digest:
            raise RuntimeError('RC joint input changed')
    elf, app = folder / 'copy.elf', folder / 'copy.bin'
    compile_fw = ['wsl', '-d', 'Ubuntu-A', '--', 'riscv64-unknown-elf-gcc',
        '-march=rv32im_zicsr', '-mabi=ilp32', '-O3', '-ffreestanding', '-nostdlib',
        '-mno-relax', '-msmall-data-limit=0', '-Wl,--no-relax',
        *(['-DCAMERA_CACHE_PROBE=1'] if args.cache_probe else []),
        *(['-DCAMERA_EVICT_PROBE=1'] if args.evict_probe else []), '-T', cpu.wsl(linker),
        *(['-DCAMERA_IRQ_PROBE=1'] if args.irq_probe else []),
        *rtos_flags, *[cpu.wsl(p) for p in fw_sources], '-lgcc', '-o', cpu.wsl(elf)]
    commands = [('firmware', compile_fw), ('image', ['wsl', '-d', 'Ubuntu-A', '--',
        'riscv64-unknown-elf-objcopy', '-O', 'binary', cpu.wsl(elf), cpu.wsl(app)]),
        ('host_link', ['wsl', '-d', 'Ubuntu-A', '--', 'g++', '-std=c++20', '-O2',
            '-I' + obj, '-I/usr/share/verilator/include', '-I/usr/share/verilator/include/vltstd',
            cpu.wsl(here / 'camera_cpu_compare.cpp'), obj + '/Vvision_native_sim__ALL.a',
            obj + '/verilated.o', obj + '/verilated_timing.o', obj + '/verilated_threads.o',
            '-pthread', '-latomic', '-o', cpu.wsl(folder / 'sim')])]
    steps = []
    for name, command in commands:
        if folder.name.endswith('_r2') and name in ['firmware', 'image']:
            continue
        row = c.step(folder, name, command, 45)
        steps.append(row)
        if row['exit_code']:
            raise RuntimeError('camera CPU preparation failed: ' + name)
    if folder.name.endswith('_r2'):
        for name in ['copy.elf', 'copy.bin']:
            shutil.copy2(rc.OUT / 'camera_cpu_copy' / name, folder / name)
    command = ['wsl', '-d', 'Ubuntu-A', '--cd', '/tmp/c10-unified-rc1-sd-runtime-fifo-r4', '--',
        cpu.wsl(folder / 'sim'), cpu.wsl(app),
        *(['rtos_probe' if args.rtos_probe else 'irq_probe' if args.irq_probe else 'evict_probe' if args.evict_probe else 'cache_probe'] if args.cache_probe else []),
        '+SD_IMAGE=' + cpu.wsl(Path(sd['card']['path']))]
    run = c.step(folder, 'run', command, 20)
    log = (folder / 'run.log').read_text(errors='replace')
    marker = 'CAMERA_REAL_FREERTOS_EVICTION_PASS' if args.rtos_probe else 'CAMERA_REAL_CPU_IRQ_EVICTION_PASS' if args.irq_probe else 'CAMERA_REAL_CPU_EVICTION_COPY_PASS' if args.evict_probe else (
        'CAMERA_STALE_FRAME_REPRODUCED' if args.cache_probe else 'CAMERA_REAL_CPU_COPY_PASS')
    passed = run['exit_code'] == 0 and marker in log and '$readmem file not found' not in log
    proof = {'status': ('PASS_REAL_CPU_RC_SPECIFIC_EVICTION_COMPONENT' if args.evict_probe else
        'PASS_REPRODUCTION_UNSAFE_CACHED_VIDEO_PATH' if args.cache_probe else
        'PASS_REAL_RC_CPU_UNCACHED_PIXEL_COPY_COMPONENT') if passed else 'FAIL',
        'scope': '64 preloaded video pixels, real application-entry D750 instructions/L1-L2/shared DMA/AXI DDR model, CPU readback and independent bytes/guards. No FreeRTOS/SD/real Camera/frame lease/NPU/OSD/BOARD claim.',
        'inputs': {str(p): c.sha(p) for p in files}, 'rc_prepared': dict(path=str(rc.OUT / 'sd_full_fifo_r4/PREPARED.json'), sha256=c.sha(rc.OUT / 'sd_full_fifo_r4/PREPARED.json')),
        'shared_generated_rtl_archive': {'path': obj + '/Vvision_native_sim__ALL.a', 'sha256': subprocess.check_output(
            ['wsl', '-d', 'Ubuntu-A', '--', 'sha256sum', obj + '/Vvision_native_sim__ALL.a']).decode().split()[0]},
        'firmware_sha256': {'elf': c.sha(elf), 'app': c.sha(app)}, 'steps': steps, 'run': run,
        'milestones': [v for v in log.splitlines() if marker in v or 'CAMERA_EXTERNAL_FRAME_UPDATED' in v],
        'rc_rtl_or_firmware_changed': False}
    if args.cache_probe:
        proof['scope'] = 'Real RC D750 app-entry instructions, first video frame warms L1; physical DDR changes after ordered CPU marker; second frame copies192 stale bytes despite fence, zero source DDR reads. This is a reproduced coherency FAILURE, not Camera integration PASS. No production RTL/firmware change.'
        proof['first_failure_evidence'] = 'CAMERA_CPU_COPY.json'
        proof['root_cause'] = {'physical_cpu': '0x80000000', 'ddr_local': '0x00000000',
            'l1_cached': True, 'l2_video_bypass_does_not_bypass_l1': True,
            'uncached_0x90000000_is_not_an_alias': 'maps distinct DDR0x10000000',
            'required_fix': 'Verified L1 maintenance or a production DMA repack path; immutable frame ownership still required.'}
    if args.evict_probe:
        proof['scope'] = 'RC-specific software fallback: real D750 app-entry CPU; stale-frame negative preserved, two external DMA-like updates then32KiB private-buffer eviction and192B copy/readback per frame. Independent physical bytes/guards and eight fresh DDR beats per frame. Not linked to RC; no real Camera, frame lease, full-frame CPU throughput, NPU or HDMI PASS.'
        proof['cache_contract'] = {'l1_sets': 64, 'ways': 4, 'line_bytes': 64,
            'eviction_buffer_cpu': '0x84600000', 'bytes': 32768, 'reads_per_eviction': 512,
            'l2_video_bypass': True, 'not_portable_maintenance': True,
            'preconditions': 'Exclusive immutable completed-video lease; no concurrent CPU/video access; reserved disjoint cacheable buffer; validate replacement policy before any CPU change.'}
    if args.irq_probe:
        proof['status'] = 'PASS_REAL_CPU_GUARDED_EVICTION_COMPONENT' if passed else 'FAIL'
        proof['scope'] = 'Real app-entry D750/cache/timer/DDR model. Preserve stale negative and two fresh192B copies. Timer expires during masked sweep, deferred handler runs after explicit enable; second sweep restores enabled MIE, invalid argument preserves MIE. Not FreeRTOS integration, frame lease, full-frame performance, Camera/HDMI or BOARD.'
        proof['milestones'] = [v for v in log.splitlines() if v.startswith('CAMERA_')]
        proof['cache_contract']['preconditions'] = 'Exclusive immutable completed-video lease, reserved32KiB buffer, single-hart M-mode; no concurrent cached accesses during sweep. MIE guard is local, not a frame/DMA ownership lock.'
    if args.rtos_probe:
        proof['status'] = 'PASS_REAL_FREERTOS_CAMERA_CACHE_COMPONENT' if passed else 'FAIL'
        proof['scope'] = 'Real app-entry D750/cache/FreeRTOS tasks and production timer port, shared DMA/DDR model. Static task, delay/ticks/critical sections; retained stale negative and two fresh192B frame copies/readback/guards with response drain. Host provides immutable tiny frame lease. Not production RC firmware, real Camera/NPU/HDMI/full-frame performance/BOARD.'
        proof['milestones'] = [v for v in log.splitlines() if v.startswith('CAMERA_')]
        proof['cache_contract']['preconditions'] = 'Exclusive immutable completed-video lease, reserved32KiB buffer, exact RC cache policy; FreeRTOS critical section excludes cached preemption during sweep. This is not a producer ownership protocol.'
    c.write(folder / 'RESULT.json', proof)
    name = 'CAMERA_EVICTION_PROBE.json' if args.evict_probe else ('CAMERA_CACHE_PROBE.json' if args.cache_probe else 'CAMERA_CPU_COPY.json')
    if args.irq_probe:
        name = 'CAMERA_IRQ_PROBE.json'
    if args.rtos_probe:
        name = 'CAMERA_RTOS_PROBE.json'
    c.write(rc.EVIDENCE / name, proof)
    print(proof['status'], flush=True)
    if not passed:
        raise RuntimeError('camera CPU copy failed; preserve first cause')


if __name__ == '__main__':
    main()
