"""Keep compact, hashed P&R evidence without committing disposable task databases."""
from pathlib import Path
import argparse
import contextlib
import gzip
import hashlib
import io
import json
import shutil
from summarize_pnr import summarize, sha


def archive(run, dst, expected=None, keep_bit=False):
    run, dst = run.resolve(), dst.resolve()
    if dst.exists():
        raise FileExistsError(dst)
    with contextlib.redirect_stdout(io.StringIO()):
        result = summarize(run, expected)
    dst.mkdir(parents=True)
    names = ('RESULT.json','INPUTS.json','timing_summary.txt','cpu_paths.txt','variant.tcl','reproduce.tcl',
             'generate_bit.tcl','RUN_STATUS.json','path_region.pcf','main170.fdc','D635_GSHARE_DECONGESTION.fdc')
    for name in names:
        if (run/name).is_file():
            shutil.copy2(run/name,dst/name)
    report = run/'prj_tasks/pnr_1/report_timing/colorbar2hdmi_ddr_test.rtr'
    compressed = dst/'timing.rtr.gz'
    with report.open('rb') as src, compressed.open('wb') as raw:
        with gzip.GzipFile(filename='',fileobj=raw,mode='wb',mtime=0,compresslevel=6) as target:
            shutil.copyfileobj(src,target)
    h=hashlib.sha256()
    with gzip.open(compressed,'rb') as f:
        for block in iter(lambda:f.read(1024*1024),b''):h.update(block)
    assert h.hexdigest()==result['report_sha256']
    pnr=run/'prj_tasks/pnr_1/place_route'
    for name in ('run_place.log','run_route.log','run_route_optimize.log','colorbar2hdmi_ddr_test_prr_route_optimize.prt'):
        if (pnr/name).is_file():shutil.copy2(pnr/name,dst/name)
    if keep_bit:
        assert result['all_constraints_met'], 'refuse to archive failed timing bit as deployable candidate'
        for p in (run/'prj_tasks/pnr_1/generate_bitstream').glob('*.sbit'):shutil.copy2(p,dst/p.name)
    manifest={'source_run':str(run),'scope':result['scope'],'board_tested':False,
              'database_sha256':{p.name:sha(p) for p in (pnr/'colorbar2hdmi_ddr_test_pnr.adf',run/'prj_tasks/pnr_1/device_map/colorbar2hdmi_ddr_test_map.adf') if p.is_file()},
              'files':{p.name:sha(p) for p in dst.iterdir() if p.is_file()}}
    (dst/'SHA256.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')
    print(json.dumps({'run':run.name,'destination':str(dst),'bytes':sum(p.stat().st_size for p in dst.iterdir() if p.is_file()),
                      'clock':result['performance']['soc_clk_170'],'all_met':result['all_constraints_met']}))


if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('run',type=Path)
    ap.add_argument('output',type=Path)
    ap.add_argument('--expected-mhz',type=float)
    ap.add_argument('--keep-bit',action='store_true')
    a=ap.parse_args();archive(a.run,a.output,a.expected_mhz,a.keep_bit)
