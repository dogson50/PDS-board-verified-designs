"""Bound generated video evidence; never delete proof or change OS policy.

Normal display stores no all-frame references. Literal diagnostic windows are
bounded and must leave disk reserve; an active cleanup checkpoint also caps
new test evidence accumulated across runs. Exceeding a budget stops before
camera/build/traffic, not by dropping frames or weakening acceptance.
"""
import ctypes
from functools import lru_cache
import json
import os
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[1]
REFERENCE_ROOT = Path('C:/Users/xj235/.codex/artifacts/pds_literal_references')
BASELINE = ROOT / 'log/storage_guard_baseline.json'
GIB = 1024**3
DISK_RESERVE = 15 * GIB
MAX_CAPTURE_BYTES = 8 * GIB
MAX_NEW_EVIDENCE_BYTES = 8 * GIB
MAX_PROJECT_BYTES = 20 * GIB


def evidence_roots():
    roots = list((ROOT / 'bitstream').glob('*/hardware/native_r0_epoch_*'))
    roots += list((ROOT / 'log').glob('native_camera_loopback_*'))
    for pattern in ('r0_delivery_*', 'shared_ring_liveness_*', 'display_launch_unit_*'):
        roots += list((ROOT / 'log').glob(pattern))
    if REFERENCE_ROOT.is_dir():
        roots += list(REFERENCE_ROOT.iterdir())
    return [p.resolve() for p in roots if p.is_dir() and not p.is_symlink() and not p.is_junction()]


@lru_cache(maxsize=1)
def _compressed_size_api():
    api = ctypes.WinDLL('kernel32', use_last_error=True).GetCompressedFileSizeW
    api.argtypes = [ctypes.c_wchar_p, ctypes.POINTER(ctypes.c_uint32)]
    api.restype = ctypes.c_uint32
    return api


def allocated_size(path):
    if os.name != 'nt':
        return path.stat().st_size
    api = _compressed_size_api()
    high = ctypes.c_uint32()
    ctypes.set_last_error(0)
    low = api(str(path), ctypes.byref(high))
    if low == 0xffffffff and ctypes.get_last_error():
        raise ctypes.WinError(ctypes.get_last_error())
    return (high.value << 32) | low


def new_evidence_bytes():
    if not BASELINE.is_file():
        raise RuntimeError('storage cleanup checkpoint missing; restore the existing checkpoint, never create/reset it implicitly')
    baseline = json.loads(BASELINE.read_text(encoding='utf-8-sig'))
    old = set(baseline['existing_test_roots'])
    total = 0
    for root in evidence_roots():
        if str(root) in old:
            continue
        for base, dirs, files in os.walk(root):
            dirs[:] = [d for d in dirs if not Path(base, d).is_symlink() and not Path(base, d).is_junction()]
            total += sum(allocated_size(Path(base, f)) for f in files)
    return total



def project_allocated_bytes(root=None):
    """Actual occupied bytes, counting hardlinks once and not following directories.

    Extended paths are required for archived executed-source paths >260 chars.
    WOF/LZX compressed regular files remain included; never treat them as absent.
    Scan fresh at preflight rather than trust a stale cleanup snapshot.
    """
    root = Path(ROOT if root is None else root).resolve()
    scan_root = Path("\\\\?\\" + str(root)) if os.name == 'nt' else root
    total = 0
    seen = set()
    for base, dirs, files in os.walk(scan_root):
        dirs[:] = [d for d in dirs if not Path(base, d).is_symlink()
                   and not Path(base, d).is_junction()]
        for name in files:
            path = Path(base, name)
            if path.is_symlink():
                raise RuntimeError('project budget cannot account for file symlink: ' + str(path))
            stat = path.stat()
            identity = (stat.st_dev, stat.st_ino)
            if identity in seen:
                continue
            seen.add(identity)
            total += allocated_size(path)
    return total


def require_project_budget(additional_bytes=0):
    if additional_bytes < 0:
        raise ValueError('nonnegative storage estimate required')
    occupied = project_allocated_bytes()
    if occupied + additional_bytes > MAX_PROJECT_BYTES:
        raise RuntimeError('project stopped: 20GiB actual project storage cap exceeded; '
                           'compact/review cold artifacts first; never delete unique evidence '
                           'or reset the 8GiB checkpoint automatically')
    return {'project_allocated_bytes': occupied,
            'project_reserved_growth_bytes': additional_bytes,
            'project_budget_bytes': MAX_PROJECT_BYTES}


def require_build_budget(work):
    path = Path(work)
    existing = path if path.exists() else path.parent
    free = shutil.disk_usage(existing).free
    if free < DISK_RESERVE + GIB:
        raise RuntimeError('PDS build stopped: require 15GiB disk reserve plus 1GiB build space; clean owned caches first')
    project = require_project_budget(GIB)
    return {'free_bytes': free, 'reserve_bytes': DISK_RESERVE, **project}


def require_capture_budget(frames, warmup=0, *, width=1280, height=720,
                           out=ROOT, reference_root=None, source='camera'):
    if frames < 1 or warmup < 0 or min(width, height) < 1:
        raise ValueError('positive capture geometry/count required')
    estimated = 2 * (frames + warmup) * width * height * 2
    if estimated > MAX_CAPTURE_BYTES:
        raise RuntimeError('capture stopped: literal source+return window exceeds 8GiB; use bounded online long-run validation, not an unlimited raw-frame dump')
    used = new_evidence_bytes()
    if used + estimated > MAX_NEW_EVIDENCE_BYTES:
        raise RuntimeError('capture stopped: new evidence would exceed the 8GiB cleanup-checkpoint budget; compact/review retained data before another full window')
    places = [Path(out)]
    if source == 'camera' and reference_root is not None:
        places.append(Path(reference_root))
    for place in places:
        existing = place
        while not existing.exists():
            existing = existing.parent
        if shutil.disk_usage(existing).free < DISK_RESERVE + estimated:
            raise RuntimeError('capture stopped: insufficient disk reserve for complete literal evidence; no camera/traffic started')
    project = require_project_budget(estimated)
    return {**project, 'estimated_raw_bytes': estimated, 'max_window_bytes': MAX_CAPTURE_BYTES,
            'new_evidence_allocated_bytes': used, 'new_evidence_budget_bytes': MAX_NEW_EVIDENCE_BYTES,
            'disk_reserve_bytes': DISK_RESERVE, 'checkpoint': str(BASELINE)}


def require_online_budget(frames, warmup_frames, *, out=ROOT,
                          reference_frames=128, assembly_frames=8,
                          verification_frames=8, receiver_buffer_bytes=8*1024*1024,
                          available_memory_bytes=None):
    """Reserve bounded literal RAM and metadata, never all-run frame storage.

    All queues/windows have finite capacities. The caller must enforce the
    metadata limit and must not silently drop references/verification results.
    This preflight is not an OS quota or permission to weaken release gates.
    """
    values = (frames, warmup_frames, reference_frames, assembly_frames,
              verification_frames, receiver_buffer_bytes)
    if any(not isinstance(v, int) or isinstance(v, bool) or v < 1 for v in values):
        raise ValueError('online frame/queue/buffer limits must be positive integers')
    if frames + warmup_frames > 108100:
        raise ValueError('one online diagnostic run is bounded to 108100 source frames')
    if receiver_buffer_bytes > 256*1024*1024:
        raise ValueError('online receive socket buffer exceeds 256MiB')
    literal_window = (reference_frames + assembly_frames + verification_frames + 10) * 1280*720*2
    if literal_window > MAX_CAPTURE_BYTES:
        raise RuntimeError('online literal window exceeds 8GiB; reduce bounded queues')
    required_memory = literal_window + receiver_buffer_bytes + 2*GIB
    if available_memory_bytes is None:
        from camera_reference_writer import available_physical_memory
        available_memory_bytes = available_physical_memory()
    if available_memory_bytes < required_memory:
        raise RuntimeError('insufficient free physical RAM for bounded online references plus 2GiB reserve')
    evidence_estimate = 32*1024*1024 + (frames + warmup_frames)*4096
    used = new_evidence_bytes()
    if used + evidence_estimate > MAX_NEW_EVIDENCE_BYTES:
        raise RuntimeError('online metadata would exceed existing 8GiB cleanup-checkpoint budget')
    place = Path(out).resolve()
    if not place.is_relative_to(ROOT.resolve()):
        raise ValueError('online evidence must stay inside this implementation workspace')
    while not place.exists():
        place = place.parent
    if shutil.disk_usage(place).free < DISK_RESERVE + evidence_estimate:
        raise RuntimeError('insufficient disk reserve for bounded online evidence')
    project = require_project_budget(evidence_estimate)
    return {**project, 'estimated_evidence_bytes': evidence_estimate,
            'estimated_literal_window_bytes': literal_window,
            'required_physical_bytes_including_reserve': required_memory,
            'available_physical_bytes': available_memory_bytes,
            'new_evidence_allocated_bytes': used, 'checkpoint': str(BASELINE),
            'max_window_bytes': MAX_CAPTURE_BYTES,
            'new_evidence_budget_bytes': MAX_NEW_EVIDENCE_BYTES,
            'disk_reserve_bytes': DISK_RESERVE, 'all_frame_files_saved': False}


if __name__ == '__main__':
    # Make the documented preflight command useful instead of silently doing
    # nothing.  Build/capture callers still use the strict functions above.
    import argparse
    parser = argparse.ArgumentParser(description='Report or reserve bounded project storage.')
    parser.add_argument('--build', action='store_true', help='reserve the standard 1 GiB build growth')
    parser.add_argument('--capture-frames', type=int, metavar='N', help='reserve a literal 1280x720 capture window')
    parser.add_argument('--warmup', type=int, default=0)
    parser.add_argument('--online-frames', type=int, metavar='N', help='reserve bounded online evidence metadata')
    args = parser.parse_args()
    if args.build:
        result = require_build_budget(ROOT / 'work_preflight')
    elif args.capture_frames is not None:
        result = require_capture_budget(args.capture_frames, args.warmup)
    elif args.online_frames is not None:
        result = require_online_budget(args.online_frames, args.warmup)
    else:
        result = {'project_allocated_bytes': project_allocated_bytes(),
                  'project_budget_bytes': MAX_PROJECT_BYTES,
                  'new_evidence_allocated_bytes': new_evidence_bytes(),
                  'disk_free_bytes': shutil.disk_usage(ROOT).free,
                  'disk_reserve_bytes': DISK_RESERVE}
    print(json.dumps(result, sort_keys=True))
