from pathlib import Path
import hashlib,json,shutil,subprocess,re,os,urllib.request,concurrent.futures
R=Path(__file__).parent;O=R/'coremark_long_r3';O.mkdir(exist_ok=False)
FLOW=Path('E:/PDS_CPU/handoff_20261009/work/soc200_optimization/soc_expansion_20261011')
REF=Path('E:/PDS_CPU/handoff_20261009/validation/soc_expansion_20261011/COREMARK_REFERENCE_r1')
TEMPLATE=Path('E:/PDS_CPU/L2_R17_COMBINED_SYNTH/board_r1/standard_benefit_build')
TC=Path('E:/PDS_CPU/handoff_20261009/work/soc200_scratch/c_backend_toolchain/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
dump=lambda p,d:p.write_text(json.dumps(d,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
reference=json.loads((REF/'CANONICAL_MANIFEST.json').read_text())
commit=reference['upstream']['commit'];gitrepo=FLOW/'coremark_reference'
canonical=O/'canonical';canonical.mkdir()
for name,h in reference['files'].items():
    data=subprocess.check_output(['git','-C',str(gitrepo),'show',commit+':'+name])
    assert hashlib.sha256(data).hexdigest()==h,name
    (canonical/name).write_bytes(data)
for name in ['README.md','barebones_porting.md','LICENSE.md']:
    data=urllib.request.urlopen(f'https://raw.githubusercontent.com/eembc/coremark/{commit}/{name}',timeout=25).read()
    (O/name).write_bytes(data)
    local=subprocess.check_output(['git','-C',str(gitrepo),'show',commit+':'+name]);assert data==local,name
dump(O/'CANONICAL_MANIFEST.json',dict(**reference,independent_git_object_verified=True))
for name in ['uart_download.py','ddr_boot.py','program_capture.py','run_suite.py','boot_exact.bin']:
    shutil.copyfile(R/'board_r1'/name,O/name)
shutil.copyfile(Path(__file__),O/'BUILD_RUNNER_FROZEN.py')
base_options=['-march=rv32im_zicsr_zifencei','-mabi=ilp32','-mcmodel=medany','-O3','-finline-functions','-finline-limit=1000','-funroll-loops','-funroll-all-loops','-ffunction-sections','-fdata-sections','-Wl,--gc-sections','-ffreestanding','-fno-builtin','-fno-pic','-fno-pie','-fno-stack-protector','-fno-asynchronous-unwind-tables','-nostdlib','-nostartfiles','-nodefaultlibs','-static','-mno-relax']
def build(location,mode):
    d=O/f'{location}_{mode}';d.mkdir()
    for f in canonical.iterdir():shutil.copyfile(f,d/f.name)
    for name in ['core_portme.c','core_portme.h']:shutil.copyfile(FLOW/'coremark_port'/name,d/name)
    header=(d/'core_portme.h').read_text().replace('DDR private; static data; L1 enabled; L2 per bit manifest', 'Boot BRAM code/data 1:1; L1I/L1D 1:1; Boot bypasses L2' if location=='boot' else 'DDR private code/data; native UI 125:200; L1/L2 1:1; write-back')
    (d/'core_portme.h').write_text(header)
    for name in ['start.S','trap.c','console.c','console.h','memory.c','soc.h']:shutil.copyfile(TEMPLATE/name,d/name)
    linker=Path('E:/PDS_CPU/handoff_20261009/validation/coremark_compare_20261012/firmware/src/link_coremark_soc.ld') if location=='boot' else TEMPLATE/'app.ld'
    shutil.copyfile(linker,d/'link.ld')
    if location=='boot':
        # The generic trap handler switches to the reserved Boot stack.
        start=(d/'start.S').read_text().replace('    li sp, 0xff00','    li sp, 0xff00')
        (d/'start.S').write_text(start)
    # The upstream general float formatter plus unrolling exceeds Boot BRAM.
    # Use a compact platform printf adapter, permitted by the bare-metal port.
    # Keep all six canonical benchmark sources and all compiler flags intact.
    shutil.copyfile(R/'coremark_uart_printf.c',d/'ee_printf.c')
    shutil.copyfile(O/'LICENSE.md',d/'LICENSE.md')
    opts=base_options+['-I',str(d),'-DITERATIONS=10000','-DTOTAL_DATA_SIZE=2000','-DSTANDALONE=1','-DPERFORMANCE_RUN='+str(int(mode=='performance')),'-DVALIDATION_RUN='+str(int(mode=='validation')),'-DFLAGS_STR="-O3 -finline-functions -finline-limit=1000 -funroll-loops -funroll-all-loops -march=rv32im_zicsr_zifencei -mabi=ilp32; complete argv in BUILD.json"','-T',str(d/'link.ld'),'-Wl,--no-relax,--build-id=none,-Map='+str(d/'coremark.map')]
    sources=['start.S','trap.c','console.c','memory.c','core_list_join.c','core_main.c','core_matrix.c','core_state.c','core_util.c','core_portme.c','ee_printf.c']
    elf=d/'coremark.elf';binary=d/'coremark.bin'
    args=[str(TC/'riscv-none-elf-gcc.exe'),*opts,*[str(d/n) for n in sources],'-lm','-lgcc','-o',str(elf)]
    cp=subprocess.run(args,capture_output=True,text=True);(d/'compile.log').write_text(cp.stdout+cp.stderr)
    dump(d/'COMMAND.json',args);assert cp.returncode==0,cp.stderr
    subprocess.run([str(TC/'riscv-none-elf-objcopy.exe'),'-O','binary',str(elf),str(binary)],check=True)
    nm=subprocess.check_output([str(TC/'riscv-none-elf-nm.exe'),'-n',str(elf)],text=True);(d/'nm.log').write_text(nm)
    syms={x.split()[2]:int(x.split()[0],16) for x in nm.splitlines() if len(x.split())==3}
    (d/'objdump.log').write_text(subprocess.check_output([str(TC/'riscv-none-elf-objdump.exe'),'-d',str(elf)],text=True))
    inputs={p.name:sha(p) for p in d.iterdir() if p.suffix in ['.c','.h','.S','.ld']}
    assert all(sha(d/n)==h for n,h in reference['files'].items())
    pp={}
    for name in ['core_main.c','core_list_join.c','core_matrix.c','core_state.c','core_util.c','core_portme.c']:
        for label,extra in [('i',['-E']),('macros',['-E','-dM'])]:
            output=subprocess.check_output([str(TC/'riscv-none-elf-gcc.exe'),*opts,*extra,str(d/name)],text=True)
            f=d/(Path(name).stem+'.'+label);f.write_text(output);pp[f.name]=sha(f)
    macros=(d/'core_main.macros').read_text()
    for expected in ['#define ITERATIONS 10000','#define TOTAL_DATA_SIZE 2000','#define MULTITHREAD 1','#define MEM_METHOD MEM_STATIC','#define SEED_METHOD SEED_VOLATILE','#define HAS_FLOAT 1']:
        assert expected in macros,expected
    if location=='boot':assert syms['__image_end']<=syms['__stack_limit'] and 0x2000+binary.stat().st_size<=0xf000
    else:
        import importlib.util
        spec=importlib.util.spec_from_file_location('host',O/'ddr_boot.py');host=importlib.util.module_from_spec(spec);spec.loader.exec_module(host)
        blob=binary.read_bytes();blob+=bytes((-len(blob))%4)
        image=host.make_image(blob,max(len(blob),(syms['__bss_end']-host.BASE+3)&~3),entry=syms['_start']);(d/'COREMARK.XBI').write_bytes(image)
    result=dict(passed=True,location=location,mode=mode,iterations=10000,upstream=reference['upstream'],unmodified_benchmark=True,all_sources_same_options=True,compiler_sha256=sha(TC/'riscv-none-elf-gcc.exe'),command=args,source_sha256=inputs,preprocessed_sha256=pp,binary_sha256=sha(binary),elf_sha256=sha(elf),binary_bytes=binary.stat().st_size,timer_bits=64,symbols=syms,nominal_hz=200000000)
    dump(d/'BUILD.json',result);print('BUILD_PASS',location,mode,binary.stat().st_size,flush=True)
    return result
results=[]
for location in ['boot','ddr']:
    for mode in ['performance','validation']:results.append(build(location,mode))
# Independent native execution supplies iteration-dependent final CRCs only.
native=O/'native_crc';native.mkdir()
for f in canonical.iterdir():shutil.copyfile(f,native/f.name)
header=(FLOW/'coremark_port/core_portme.h').read_text().replace('#define HAS_STDIO 0','#define HAS_STDIO 1').replace('#define HAS_PRINTF 0','#define HAS_PRINTF 1').replace('#define COMPILER_FLAGS FLAGS_STR','#define COMPILER_FLAGS "native CRC oracle -O2"')
(native/'core_portme.h').write_text(header)
(native/'core_portme.c').write_text('''#include "coremark.h"
#include <time.h>
#if PERFORMANCE_RUN
volatile ee_s32 seed1_volatile=0,seed2_volatile=0;
#else
volatile ee_s32 seed1_volatile=0x3415,seed2_volatile=0x3415;
#endif
volatile ee_s32 seed3_volatile=0x66,seed4_volatile=ITERATIONS,seed5_volatile=0;
ee_u32 default_num_contexts=1;
static clock_t b,e;
void start_time(void){b=clock();} void stop_time(void){e=clock();}
CORE_TICKS get_time(void){return e-b;} secs_ret time_in_secs(CORE_TICKS t){return (double)t/CLOCKS_PER_SEC;}
void portable_init(core_portable*p,int*a,char*v[]){(void)a;(void)v;p->portable_id=1;}
void portable_fini(core_portable*p){p->portable_id=0;}
''')
env=os.environ.copy();env['PATH']='C:/msys64/ucrt64/bin;'+env['PATH'];golden={}
for mode in ['performance','validation']:
    args=['C:/msys64/ucrt64/bin/gcc.exe','-O2','-DITERATIONS=10000','-DTOTAL_DATA_SIZE=2000','-DPERFORMANCE_RUN='+str(int(mode=='performance')),'-DVALIDATION_RUN='+str(int(mode=='validation')),'-I',str(native),*[str(native/n) for n in ['core_main.c','core_list_join.c','core_matrix.c','core_state.c','core_util.c','core_portme.c']],'-o',str(native/(mode+'.exe'))]
    cp=subprocess.run(args,capture_output=True,text=True,env=env);(native/(mode+'_compile.log')).write_text(cp.stdout+cp.stderr);assert cp.returncode==0,cp.stderr
    cp=subprocess.run([str(native/(mode+'.exe'))],capture_output=True,text=True,env=env,timeout=60);text=cp.stdout+cp.stderr;(native/(mode+'.log')).write_text(text)
    crc={k:re.findall(k+r'\s*:\s*0x([0-9a-fA-F]+)',text) for k in ['seedcrc','crclist','crcmatrix','crcstate','crcfinal']}
    assert all(len(x)==1 for x in crc.values()) and not any('ERROR! '+k in text for k in ['list','matrix','state'])
    golden[mode]=dict(crc=crc,command=args,log_sha256=sha(native/(mode+'.log')),qualification='native host CRC oracle only; not an FPGA score')
    print('NATIVE_CRC',mode,crc,flush=True)
dump(native/'GOLDEN.json',golden)
# UART-triggered clock witness at Boot address, unrelated to benchmark timing.
clock=O/'clock_probe';clock.mkdir()
for name in ['start.S','console.c','console.h','memory.c','soc.h']:shutil.copyfile(TEMPLATE/name,clock/name)
shutil.copyfile(FLOW/'firmware/clock_probe.c',clock/'clock_probe.c');shutil.copyfile(TEMPLATE/'trap.c',clock/'trap.c')
shutil.copyfile(O/'boot_performance/link.ld',clock/'link.ld')
args=[str(TC/'riscv-none-elf-gcc.exe'),*base_options[:3],'-O2','-ffreestanding','-fno-builtin','-fno-pic','-fno-pie','-mno-relax','-nostdlib','-nostartfiles','-nodefaultlibs','-I',str(clock),'-T',str(clock/'link.ld'),*[str(clock/n) for n in ['start.S','trap.c','console.c','memory.c','clock_probe.c']],'-lgcc','-o',str(clock/'clock.elf')]
cp=subprocess.run(args,capture_output=True,text=True);(clock/'compile.log').write_text(cp.stdout+cp.stderr);assert cp.returncode==0,cp.stderr
subprocess.run([str(TC/'riscv-none-elf-objcopy.exe'),'-O','binary',str(clock/'clock.elf'),str(clock/'clock.bin')],check=True)
dump(clock/'BUILD.json',dict(command=args,binary_sha256=sha(clock/'clock.bin')))
dump(O/'BUILD_RESULT.json',dict(passed=True,builds=results,bitstream_sha256=json.loads((R/'BOARD_RESULT.json').read_text())['bitstream']['sha256'],iterations=10000))
print('LONG_BUILDS_AND_GOLDEN_PASS',flush=True)
