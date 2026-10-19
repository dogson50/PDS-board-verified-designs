"""Run PDS in its project directory, with a per-run lock and resource telemetry."""
from pathlib import Path
import argparse
import json
import os
import subprocess
import time
import psutil
from summarize_pnr import summarize
import contextlib
import io


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('script', type=Path)
    ap.add_argument('--pds', default='A:/pango/PDS_2025.2-ads/bin/pds_shell.exe')
    a = ap.parse_args()
    script = a.script.resolve()
    run = script.parent
    lock = run / '.pds_runner.lock'
    # Refuse a duplicate run; a stale lock needs explicit examination.
    with lock.open('x') as f:
        json.dump({'pid': os.getpid(), 'script': str(script), 'started': time.time()}, f)
    status = {'script': str(script), 'started': time.time(), 'priority': 'HIGH', 'samples': []}
    log = run / (script.stem + '.runner.log')
    try:
        if log.exists():
            raise FileExistsError(log)
        with log.open('wb') as f:
            proc = subprocess.Popen([a.pds, '-file', str(script)], cwd=run, stdout=f, stderr=subprocess.STDOUT,
                                    creationflags=subprocess.HIGH_PRIORITY_CLASS | subprocess.CREATE_NO_WINDOW)
            root = psutil.Process(proc.pid)
            status['pds_pid'] = proc.pid
            while proc.poll() is None:
                processes = []
                try:
                    for p in [root] + root.children(recursive=True):
                        try:
                            p.nice(psutil.HIGH_PRIORITY_CLASS)
                            processes.append({'pid': p.pid, 'name': p.name(), 'rss': p.memory_info().rss,
                                              'cpu_seconds': sum(p.cpu_times()[:2])})
                        except (psutil.NoSuchProcess, psutil.AccessDenied):
                            pass
                except psutil.NoSuchProcess:
                    pass
                status['samples'].append({'time': time.time(), 'available_ram': psutil.virtual_memory().available,
                                          'processes': processes})
                (run / 'RUN_STATUS.json').write_text(json.dumps(status, indent=2), encoding='utf-8')
                time.sleep(5)
        status['exit_code'] = proc.returncode
        status['finished'] = time.time()
        text = log.read_text(errors='replace')
        status['tool_errors'] = [s for s in text.splitlines() if s.startswith('E:') or 'Failed to execute the script' in s]
        report = run/'prj_tasks/pnr_1/report_timing/colorbar2hdmi_ddr_test.rtr'
        if report.is_file() and report.stat().st_mtime >= status['started']:
            manifest = json.loads((run/'INPUTS.json').read_text()) if (run/'INPUTS.json').is_file() else {}
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    timing = summarize(run, manifest.get('actual_requested_mhz'))
                status['timing'] = {'all_constraints_met': timing['all_constraints_met'],
                                    'clock': timing['performance']['soc_clk_170'],
                                    'report_sha256': timing['report_sha256']}
            except Exception as exc:
                status['tool_errors'].append('STA evidence validation: '+repr(exc))
        (run / 'RUN_STATUS.json').write_text(json.dumps(status, indent=2), encoding='utf-8')
        print(json.dumps({k: v for k, v in status.items() if k != 'samples'}, indent=2))
        if status['tool_errors'] or proc.returncode:
            raise SystemExit(1)
    finally:
        lock.unlink()


if __name__ == '__main__':
    main()
