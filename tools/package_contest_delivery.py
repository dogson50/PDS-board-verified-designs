"""Assemble contest review material from frozen inputs; never open board I/O."""
import argparse
import base64
import csv
from collections import Counter
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import urllib.request
import xml.etree.ElementTree as ET
import zipfile

REPO = Path(__file__).resolve().parents[1]
REVISION = '4c4e3885428c55e1f3c4b3ed02062dfd1552c1e5'
BASE = Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
DEMO = BASE / 'async_video_20261103_r1/raw_fcs_repair_r1/demo_continuous_r1'
FREEZE = Path('A:/PDS-D750-contest-freezes/C10_COCO80_CONTINUOUS_DEMO_20261103_4c4e388')
REMOTE = 'C:/Users/xj_desktop/c10_async_demo_continuous_20261103_r1'
HOST = 'xj_desktop@xiaojun.tail1d9244.ts.net'
KEY = str(Path.home() / '.ssh/id_ed25519_a800')


def read_json(path):
    return json.loads(path.read_text('utf-8-sig'))


def finalize_staging(staging, output):
    """Export only the recorded allowlist from an interrupted staging directory."""
    manifest = read_json(staging / 'PACKAGE_CONTENTS.json')
    files = manifest['files']
    output.mkdir(parents=True, exist_ok=False)
    for name in files:
        dest = output / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(staging / name, dest)
    updates = [(src, Path('docs') / src.name)
               for src in sorted((REPO / 'docs/contest_delivery_20261103').glob('*.md'))]
    updates += [(REPO / 'docs/contest_delivery_20261103/README_CN.md', Path('README_CN.md')),
                (Path(__file__), Path('tools/package_contest_delivery.py'))]
    for src, relative in updates:
        dest = output / relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, dest)
        data = dest.read_bytes()
        files[relative.as_posix()] = dict(origin=str(src), role='delivery documentation or offline packaging script',
                                         bytes=len(data), sha256=hashlib.sha256(data).hexdigest())
    whitelist = output / 'SOURCE_WHITELIST.csv'
    with whitelist.open('w', newline='', encoding='utf-8-sig') as stream:
        writer = csv.writer(stream)
        writer.writerow(['packaged_path', 'original_path', 'role', 'bytes', 'sha256'])
        for name, row in sorted(files.items()):
            if name != 'SOURCE_WHITELIST.csv':
                writer.writerow([name, row['origin'], row['role'], row['bytes'], row['sha256']])
    data = whitelist.read_bytes()
    files['SOURCE_WHITELIST.csv'].update(bytes=len(data), sha256=hashlib.sha256(data).hexdigest())
    manifest.update(created_at=datetime.now().astimezone().isoformat(), staging=str(staging),
                    build_relocated_verified=False, archive_allowlist_only=True)
    (output / 'PACKAGE_CONTENTS.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', 'utf-8')
    archive = output.with_suffix('.zip')
    with zipfile.ZipFile(archive, 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zipped:
        for name in sorted(list(files) + ['PACKAGE_CONTENTS.json']):
            zipped.write(output / name, Path(output.name) / name)
    with zipfile.ZipFile(archive) as zipped:
        if zipped.testzip() is not None:
            raise ValueError('Archive CRC failure')
    print(json.dumps(dict(package=str(output), archive=str(archive), files=len(files) + 1,
                          archive_bytes=archive.stat().st_size,
                          archive_sha256=hashlib.sha256(archive.read_bytes()).hexdigest(),
                          source_dependency_count=manifest['source_dependency_count']), ensure_ascii=False))


def build(output, resume=False):
    output.mkdir(parents=True, exist_ok=resume)
    physical = DEMO / 'soc_synth_r1'
    package = read_json(FREEZE / 'board_package_r1/PACKAGE.json')
    inputs = read_json(physical / 'INPUTS.json')
    receipts = {}
    copied_sources = set()

    def record(dest, origin, role, expected=None):
        data = dest.read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        if expected and digest != expected:
            raise ValueError('Frozen input differs: ' + str(origin))
        receipts[dest.relative_to(output).as_posix()] = dict(
            origin=str(origin), role=role, bytes=len(data), sha256=digest)

    def copy(src, relative, role, expected=None):
        dest = output / relative
        if dest.relative_to(output).as_posix() in receipts:
            return dest
        dest.parent.mkdir(parents=True, exist_ok=True)
        data = src.read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        if expected and digest != expected:
            raise ValueError('Frozen input differs: ' + str(src))
        dest.write_bytes(data)
        receipts[dest.relative_to(output).as_posix()] = dict(
            origin=str(src), role=role, bytes=len(data), sha256=digest)
        return dest

    def generated(relative, value):
        dest = output / relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', 'utf-8')
        record(dest, 'generated by package_contest_delivery.py', 'generated receipt')

    journal = DEMO / 'board_acceptance_r1/checkpoint_15min/inferences.jsonl'
    journal_bytes = journal.read_bytes()
    rows = [json.loads(line) for line in journal_bytes.decode('utf-8-sig').splitlines() if line.strip()]
    box_counts, frame_counts, examples = Counter(), Counter(), {}
    for row in rows:
        classes = set()
        for box in row['boxes']:
            words = box['raw_words']
            class_id, score = words[4] >> 16, words[4] & 65535
            box_counts[class_id] += 1
            classes.add(class_id)
            if class_id not in examples:
                examples[class_id] = dict(
                    source_sequence=row['source_sequence'], network_id=row['network_id'],
                    source_stamp_ms=row['source_stamp_ms'], generation=row['generation'],
                    bbox=words[:4], class_id=class_id, score_q0_16=score,
                    score=score / 65536.0, raw_words=words)
        frame_counts.update(classes)
    generated('observations/DETECTION_CLASS_EVIDENCE.json', dict(
        source=str(journal), source_sha256=hashlib.sha256(journal_bytes).hexdigest(),
        scope='Existing live checkpoint journal; predictions,not labelled accuracy or a new board run',
        records=len(rows), empty_records=sum(not row['boxes'] for row in rows),
        first_source_sequence=rows[0]['source_sequence'], last_source_sequence=rows[-1]['source_sequence'],
        total_detection_records=sum(box_counts.values()),
        maximum_boxes_per_record=max(len(row['boxes']) for row in rows),
        per_class=[dict(class_id=c, boxes=box_counts[c], frames=frame_counts[c], first_example=examples[c])
                   for c in sorted(box_counts)]))

    for folder in ['board_package_r1', 'qualification', 'source']:
        for src in sorted((FREEZE / folder).rglob('*')):
            if src.is_file():
                copy(src, src.relative_to(FREEZE), 'existing frozen release')
    for name in ['FREEZE_MANIFEST.json', 'SHA256_ALL_FILES.csv', 'README_CN.md']:
        copy(FREEZE / name, Path('freeze_receipt') / name, 'original freeze receipt')
    for src in sorted((REPO / 'docs/contest_delivery_20261103').glob('*.md')):
        copy(src, Path('docs') / src.name, 'review documentation')
    copy(REPO / 'docs/contest_delivery_20261103/README_CN.md', 'README_CN.md', 'review entry')
    for name in ['async_soc.pds', 'INPUTS.json', 'synth.tcl', 'impl.tcl', 'effective.fdc',
                 'routed_extra.fdc', 'async.scf', 'dev_map_entry2.tcl', 'place.tcl',
                 'route.tcl', 'route_optimize.tcl', 'sta.tcl', 'bitstream.tcl']:
        copy(physical / name, Path('project/original') / name, 'original PDS metadata; do not execute')

    roots = [(physical / 'source', 'current'),
             (BASE / 'rc2_video_diag_r1', 'base'),
             (BASE / 'npu_target_mirror_repair_20261102_r1', 'mirror'),
             (REPO / 'designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core', 'legacy_core'),
             (physical, 'physical_aux')]

    def source_dest(path):
        for root, alias in roots:
            if path == root or root in path.parents:
                return Path('source/rtl') / alias / path.relative_to(root)
        raise ValueError('Unmapped source root: ' + str(path))

    include_dirs = [BASE / 'rc2_video_diag_r1/source/include', BASE / 'rc2_video_diag_r1/source', roots[3][0]]
    pending = [Path(name).resolve() for name in inputs]
    project = ET.parse(physical / 'async_soc.pds')
    for item in project.findall('.//members[@category="design_set"]//inputs/item[@type="FILE"]'):
        if item.get('file'):
            pending.append((physical / item.get('file')).resolve())
    pending += list(include_dirs[0].glob('*.vh'))
    pending += [physical / 'snapshot/source/soc/boot_image.memh', physical / 'silu.mem']
    while pending:
        src = pending.pop().resolve()
        if src in copied_sources:
            continue
        copied_sources.add(src)
        role = 'actual PDS input or referenced dependency'
        if roots[3][0] in src.parents:
            role = 'supplemental legacy include from tracked source;not a separate PDS input'
        copy(src, source_dest(src), role, inputs.get(src.as_posix()))
        if src.suffix == '.idf':
            for item in ET.parse(src).findall('.//file_list/source/file[@pathname]'):
                pending.append((src.parent / item.get('pathname')).resolve())
        if src.suffix.lower() in {'.v', '.sv', '.vh'}:
            text = src.read_text('utf-8-sig')
            references = re.findall(r'^\s*`include\s+"([^"]+)"', text, re.M)
            references += re.findall(r'"([^"\r\n]+\.(?:memh?|hex))"', text)
            for name in references:
                candidates = [Path(name)] if Path(name).is_absolute() else [
                    src.parent / name, physical / name] + [folder / name for folder in include_dirs]
                found = next((p for p in candidates if p.is_file()), None)
                if found:
                    pending.append(found.resolve())
                else:
                    raise ValueError('Missing include/ROM dependency: %s in %s' % (name, src))

    source_archive = output / 'source/build_scripts_4c4e388.zip'
    subprocess.run(['git', 'archive', '--format=zip', '--output', str(source_archive), REVISION, '--',
                    'ARCHITECTURE.md', 'experiments/vision_async', 'experiments/vision_video',
                    'experiments/vision_closure', 'tools',
                    'designs/v0.2.0-r0-ethernet-camera-720p/tools/native_winsock_wirepaced_v2_sender.cs',
                    'docs/HISTORY_INDEX_CN.md'], cwd=REPO, check=True)
    record(source_archive, 'git:' + REVISION, 'explicit Git source allowlist')
    model = Path('A:/PDS-D750-c10-golden-inputs-20261028/sim/deps/workload/connected_graph.json')
    copy(model, 'source/model/connected_graph.json', 'frozen Graph74 descriptor; not training checkpoint')

    licenses = ['third_party/pango-riscv-cpu/LICENSE', 'third_party/ddr-multichannel-dma/LICENSE',
                'third_party/ddr-multichannel-dma/NOTICE', 'third_party/p125-npu/NOTICE.md',
                'third_party/pango-riscv-cpu/third_party/coremark/LICENSE.md',
                'designs/v0.5.0-d750-lcd-touch-freertos-o3/software/freertos_demo/FreeRTOS-Kernel/LICENSE.md']
    for name in licenses:
        copy(REPO / name, Path('licenses') / name, 'original third-party notice')
    apache_url = 'https://www.apache.org/licenses/LICENSE-2.0.txt'
    apache = output / 'licenses/APACHE-2.0.txt'
    with urllib.request.urlopen(apache_url, timeout=20) as response:
        apache.write_bytes(response.read())
    record(apache, apache_url, 'official Apache-2.0 license text for marked biRISC-V files')

    ssh_dir = Path(os.environ['SystemRoot']) / ('Sysnative' if os.environ.get('PROCESSOR_ARCHITEW6432') else 'System32') / 'OpenSSH'
    ssh_options = ['-i', KEY, '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes',
                   '-o', 'StrictHostKeyChecking=yes', '-o', 'ConnectTimeout=8']
    runtime_root = 'C:/Users/xj_desktop/c10_rc2_first_board_20261102'
    runtime = [(runtime_root + '/' + name, Path('runtime/qualified_runtime') / name, digest)
               for name, digest in package['qualified_runtime'].items()]
    runtime += [
        ('C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.2.0-r0-ethernet-camera-720p/tools/native_winsock_wirepaced_v2_sender.exe',
         Path('runtime/native_winsock_wirepaced_v2_sender.exe'), package['native_sender_sha256']),
        ('C:/Users/xj_desktop/d750_v06_runtime_20261022/designs/v0.6.0-d750-175-camera-touch-integration/host/board_link_v06.py',
         Path('runtime/board_link_v06.py'), package['board_link_sha256']),
        (REMOTE + '/field_service.py', Path('runtime/field_service.py'), None)]
    for remote, relative, expected in runtime:
        dest = output / relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run([str(ssh_dir / 'scp.exe'), *ssh_options, HOST + ':' + remote, str(dest)],
                       check=True, timeout=35, capture_output=True)
        record(dest, HOST + ':' + remote, 'existing qualified runtime; SCP read only', expected)
    generated('runtime/RUNTIME_PATHS.json', [dict(original=remote, packaged=relative.as_posix(), sha256=expected)
                                            for remote, relative, expected in runtime])

    # Observe the existing processes and journal; this never probes UART/JTAG or acquires a lock.
    query = "$ErrorActionPreference='Stop'; $root='" + REMOTE + "'; " + r'''
    $service=Get-Content ($root+'/LIVE_SERVICE.json') -Raw | ConvertFrom-Json;
    $processes=@(Get-CimInstance Win32_Process | Where-Object {$_.Name -match 'python|async_sender|cdt_cfg_shell|openocd|putty|teraterm'} | Select-Object ProcessId,ParentProcessId,SessionId,CreationDate,Name,CommandLine);
    [pscustomobject]@{observed_at=(Get-Date -Format o);service=$service;processes=$processes;
      lock_path='E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock';
      lock_file_present=(Test-Path 'E:/PDS_CPU/handoff_20261009/work/soc200_scratch/volatile_board_access.lock');
      result_present=(Test-Path ($root+'/board_result/RESULT.json'));
      last_boot=(Get-CimInstance Win32_OperatingSystem).LastBootUpTime} | ConvertTo-Json -Depth 12
    '''
    encoded = base64.b64encode(query.encode('utf-16-le')).decode('ascii')
    observation = subprocess.run([str(ssh_dir / 'ssh.exe'), *ssh_options, HOST,
                                  'powershell -NoProfile -NonInteractive -EncodedCommand ' + encoded],
                                 check=True, capture_output=True, timeout=35)
    value = json.loads(observation.stdout.decode('utf-8-sig'))
    generated('observations/HOST_PROCESSES.json', value)
    generated('observations/LOCK_EVIDENCE.json', dict(
        scope='Process/journal and qualified exclusive context,not an invasive OS lock-owner query',
        runner_pid=value['service']['runner_pid'],
        runner_alive=any(p['ProcessId'] == value['service']['runner_pid'] for p in value['processes']),
        contract='npu_async_board_run.py calls run_stream inside with guard.exclusive();unlock only on context exit',
        new_lock_acquired=False, board_io_opened=False))
    for label in ['contest_delivery_status_20261103_1923', 'demo_continuous_r1_handover_1849']:
        for name in ['TRANSPORT.json', 'stdout', 'stderr']:
            src = DEMO / 'transport' / label / name
            copy(src, Path('observations') / label / name, 'existing read-only transport original')

    status = subprocess.run(['git', 'status', '--porcelain=v1'], cwd=REPO, check=True,
                            capture_output=True, encoding='utf-8').stdout
    with (output / 'DIRTY_CLASSIFICATION.csv').open('w', newline='', encoding='utf-8-sig') as stream:
        writer = csv.writer(stream)
        writer.writerow(['git_status', 'path', 'category', 'action'])
        for line in status.splitlines():
            name = line[3:]
            if name.startswith('evidence/C10_RC2_NPU_TARGET_OSD_20261102/'):
                category = '历史大原件;原始失败/输入/张量留存'
            elif name.startswith('evidence/'):
                category = '最小证据/唯一状态账本'
            elif name.startswith('docs/contest_delivery_') or name == 'tools/package_contest_delivery.py':
                category = '本轮必要提交文档/离线打包脚本'
            elif name.startswith('docs/'):
                category = '历史用户指令证据;非正式报告'
            elif 'face_feasibility' in name:
                category = '无关本轮;暂停Face可行性'
            else:
                category = '历史必要源码/诊断工具;未纳入冻结功能源码'
            writer.writerow([line[:2], name, category, '保留原地;不自动清理或暂存'])
    record(output / 'DIRTY_CLASSIFICATION.csv', 'git status --porcelain=v1', 'worktree classification')

    with (output / 'SOURCE_WHITELIST.csv').open('w', newline='', encoding='utf-8-sig') as stream:
        writer = csv.writer(stream)
        writer.writerow(['packaged_path', 'original_path', 'role', 'bytes', 'sha256'])
        for name, row in sorted(receipts.items()):
            writer.writerow([name, row['origin'], row['role'], row['bytes'], row['sha256']])
    record(output / 'SOURCE_WHITELIST.csv', 'generated from copied input receipts', 'package allowlist')
    manifest = dict(type='REVIEW_PACKAGE_CONTENT_RECEIPT_NOT_PROGRESS_LEDGER',
                    created_at=datetime.now().astimezone().isoformat(), source_commit=REVISION,
                    frozen_inputs_modified=False, board_actions=False, eda_tasks_started=False,
                    actual_pds_input_count=len(inputs), source_dependency_count=len(copied_sources),
                    files=receipts, missing_artifact='Physical demo recording pending;formal report handled separately')
    (output / 'PACKAGE_CONTENTS.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', 'utf-8')
    archive = output.with_suffix('.zip')
    with zipfile.ZipFile(archive, 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zipped:
        for name in sorted(list(receipts) + ['PACKAGE_CONTENTS.json']):
            zipped.write(output / name, Path(output.name) / name)
    with zipfile.ZipFile(archive) as zipped:
        if zipped.testzip() is not None:
            raise ValueError('Archive CRC failure')
    print(json.dumps(dict(package=str(output), archive=str(archive), files=len(receipts) + 1,
                          bytes=sum(row['bytes'] for row in receipts.values()),
                          source_dependency_count=len(copied_sources),
                          observed_at=value['observed_at'], service_status=value['service']['status'],
                          inferences=value['service']['metrics']['inferences']), ensure_ascii=False), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--resume', action='store_true', help='Resume this script\'s incomplete staging directory')
    parser.add_argument('--from-staging', type=Path, help='Finalize an existing content receipt without new remote reads')
    args = parser.parse_args()
    if args.from_staging:
        finalize_staging(args.from_staging, args.output)
    else:
        build(args.output, args.resume)
