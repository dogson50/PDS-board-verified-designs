from pathlib import Path
import concurrent.futures, hashlib, json, re, shutil, subprocess, time, os, zipfile

ARTIFACT = Path(__file__).resolve().parents[1]
RELEASE = ARTIFACT.parents[1] / 'designs/v0.4.0-d750-d715-cpu170'
LAB = Path(os.environ.get('D750_OUTPUT', 'A:/PDS-D750-reproduce-new'))
MS = Path(os.environ.get('D750_MODELSIM', 'A:/modletech64_2020.4/win64'))
CANDIDATE_CPU = os.environ.get('D750_CANDIDATE_CPU')
INPUTS = ARTIFACT/'inputs'
EXPECTED = json.loads((RELEASE/'evidence/cache_sim/CACHE_HIT_RATE_RESULT.json').read_text())

def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def command(args, cwd, name):
    started = time.monotonic()
    with (cwd/(name+'.log')).open('wb') as log:
        p = subprocess.run(list(map(str,args)), cwd=cwd, stdout=log, stderr=subprocess.STDOUT, timeout=1200)
    text = (cwd/(name+'.log')).read_text(errors='replace')
    if p.returncode or '** Error' in text or '** Fatal' in text:
        raise RuntimeError(name+': '+text[-5000:])
    return text, time.monotonic()-started

def run_mode(mode):
    dst = LAB/'simulation'/mode
    dst.mkdir(parents=True, exist_ok=False)
    inputs = INPUTS
    manifest = {}
    for name, expected in EXPECTED['source_hashes'].items():
        if name=='axi_memory_port.sv':
            data=(inputs/name).read_bytes()
        else:
            with zipfile.ZipFile(RELEASE/'archives/frozen_source.zip') as archive:
                matches=[n for n in archive.namelist() if n.startswith('snapshot/source/') and n.endswith('/'+name)]
                assert len(matches)==1, (name,matches)
                data=archive.read(matches[0])
        assert hashlib.sha256(data).hexdigest()==expected, name
        if name == 'VexiiRiscv.v' and CANDIDATE_CPU:
            data = Path(CANDIDATE_CPU).resolve().read_bytes()
        (dst/name).write_bytes(data)
        manifest[name]=hashlib.sha256(data).hexdigest()
    assert sha(inputs/'tb_d2el.sv')==EXPECTED['testbench_sha256']
    shutil.copy2(inputs/'tb_d2el.sv',dst/'tb_d2el.sv')
    firmware=INPUTS/'firmware'/mode
    for name,key in [('coremark.elf','elf_sha256'),('firmware.memh','firmware_memh_sha256')]:
        assert sha(firmware/name)==EXPECTED['firmware'][mode][key]
        shutil.copy2(firmware/name,dst/('ddr_firmware.memh' if name.endswith('memh') else name))
    boot=[0]*16384;boot[0x2000//4]=0x840002b7;boot[0x2004//4]=0x00028067
    (dst/'firmware.memh').write_bytes(''.join(f'{v:08x}\n' for v in boot).encode())
    (dst/'inputs.json').write_text(json.dumps(manifest,indent=2))
    command([MS/'vlib.exe','work'],dst,'vlib')
    files=[dst/n for n in manifest if Path(n).suffix in ('.v','.sv')]
    command([MS/'vlog.exe','-quiet','-sv','+incdir+'+str(dst),*files,dst/'tb_d2el.sv'],dst,'vlog')
    text,seconds=command([MS/'vsim.exe','-batch','-modelsimini',MS.parent/'modelsim.ini','-wlf','nul','work.tb_d2el','+DDR_MODE','-do','run -all; quit -f'],dst,'vsim')
    crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',text) for k in ['seedcrc','crclist','crcmatrix','crcstate','crcfinal']}
    counter=re.findall(r'CM_COUNTERS cycles=([0-9a-fA-F]+) retired_bracket=([0-9a-fA-F]+)',text)
    stats=re.findall(r'CACHE_STATS l1i_access=(\d+) l1i_miss=(\d+) l1d_load_access=(\d+) l1d_load_miss=(\d+) l2_hits=(\d+) l2_misses=(\d+) ddr_reads=(\d+) ddr_writes=(\d+)',text)
    original=next(x for x in EXPECTED['runs'] if x['mode']==mode)
    assert len(counter)==len(stats)==1 and 'UART:CM_DONE' in text and crc==original['crc']
    cycles,retired=[int(x,16) for x in counter[0]]
    values=list(map(int,stats[0]))
    l1=original['l1_counters_timed_window'];l2=original['l2_counters_timed_window']
    expected=[l1['i_access'],l1['i_miss'],l1['d_load_access'],l1['d_load_miss'],l2['hits'],l2['misses'],l2['ddr_reads'],l2['ddr_writes']]
    result=dict(mode=mode,passed=True,cycles=cycles,retired_wider_bracket=retired,crc=crc,stats=values,original_cycles=original['cycles'],original_stats=expected,exact_match=cycles==original['cycles'] and values==expected,seconds=seconds,scope='CPU/L1/L2 + behavioral AXI DDR; no physical DDR PHY',official_long_test=False,short_run_time_warning_expected=True)
    result['candidate_cpu'] = str(Path(CANDIDATE_CPU).resolve()) if CANDIDATE_CPU else None
    result['source_sha256'] = manifest
    (dst/'RESULT.json').write_text(json.dumps(result,indent=2));print(json.dumps(result),flush=True)
    return result

if __name__=='__main__':
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        result=list(pool.map(run_mode,['performance','validation']))
    (LAB/'simulation/RESULT.json').write_text(json.dumps(result,indent=2))
