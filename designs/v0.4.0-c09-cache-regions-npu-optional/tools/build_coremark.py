"""Replay the four frozen build argvs into a separate directory; no UART/JTAG."""
from pathlib import Path
import argparse,json,shutil,subprocess,hashlib
p=argparse.ArgumentParser();p.add_argument('--compiler',required=True,type=Path);p.add_argument('--destination',required=True,type=Path);a=p.parse_args()
r=Path(__file__).resolve().parents[1];dst=a.destination.resolve();compiler=a.compiler.resolve()
if dst.exists():raise SystemExit('Destination must not exist.')
if not compiler.is_file():raise SystemExit('Compiler does not exist.')
objcopy=compiler.with_name(compiler.name.replace('gcc','objcopy'))
if not objcopy.is_file():raise SystemExit('Expected matching objcopy next to compiler.')
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
dst.mkdir(parents=True)
for name in ('boot_performance','boot_validation','ddr_performance','ddr_validation'):
    original=r/'evidence/coremark_long'/name
    b=json.loads((original/'BUILD.json').read_text());d=dst/name;d.mkdir()
    for filename,h in b['source_sha256'].items():
        assert sha(original/filename)==h,filename
        shutil.copyfile(original/filename,d/filename)
    old=b['command'][-1].rsplit('\\',1)[0].replace('\\','/')
    # Windows records use backslashes; normalize only arguments, never source bytes.
    argv=[str(compiler)]+[s.replace('\\','/').replace(old,d.as_posix()) for s in b['command'][1:]]
    cp=subprocess.run(argv,capture_output=True,text=True)
    (d/'compile.log').write_text(cp.stdout+cp.stderr,encoding='utf-8')
    if cp.returncode:raise SystemExit(f'{name}: compile failed; see compile.log')
    subprocess.run([str(objcopy),'-O','binary',str(d/'coremark.elf'),str(d/'coremark.bin')],check=True)
    record={'original_build_sha256':sha(original/'BUILD.json'),'command':argv,'compiler_sha256':sha(compiler),
        'compiler_version':subprocess.check_output([str(compiler),'--version'],text=True),
        'elf_sha256':sha(d/'coremark.elf'),'binary_sha256':sha(d/'coremark.bin'),
        'matches_measured_binary':sha(d/'coremark.bin')==b['binary_sha256'],
        'qualification':'Rebuilt software only; not a new board run. DDR XBI can be made using the archived ddr_boot.py make_image and original image header/mem_bytes.'}
    (d/'BUILD_REPLAY.json').write_text(json.dumps(record,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(name,'PASS','same binary:',record['matches_measured_binary'])
