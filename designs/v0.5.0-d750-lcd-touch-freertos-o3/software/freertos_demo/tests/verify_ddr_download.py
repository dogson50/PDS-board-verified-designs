"""Exercise production DDR loader CRC/range/parser with host transport only."""
from pathlib import Path
import hashlib
import json
import os
import struct
import subprocess
import sys

R=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(R/'tools'))
from package_firmware import parse_bundle
from uart_download import ddr_frame,CMD_WRITE,CMD_RUN,CMD_PING

out=Path(sys.argv[1]).resolve(); out.mkdir(parents=True,exist_ok=False)
build=R/'software/freertos_demo/build'; startup=R/'software/freertos_demo/startup'
blob=(build/'freertos_demo.bin').read_bytes()
loader,address,image=parse_bundle(blob)
harness=r'''
#define XINGSHU_DDR_LOADER_HOST_TEST 1
#include "ddr_loader.c"
#include <assert.h>
#include <string.h>
#include <fcntl.h>
#include <io.h>
static uint8_t memory[APP_IMAGE_BYTES+64];
static const char *output;
volatile uint8_t *host_ddr(uint32_t address) {
    assert(address>=APP_IMAGE_ADDRESS&&address-APP_IMAGE_ADDRESS<=APP_IMAGE_BYTES);
    return memory+32+(address-APP_IMAGE_ADDRESS);
}
void host_application_start(void) {
    unsigned i; FILE *f;
    for(i=0;i<32;++i) assert(memory[i]==0xa5&&memory[APP_IMAGE_BYTES+32+i]==0xa5);
    f=fopen(output,"wb"); assert(f);
    assert(fwrite(memory+32,1,APP_IMAGE_BYTES,f)==APP_IMAGE_BYTES); fclose(f);
    exit(0);
}
int main(int argc,char **argv) {
    _setmode(_fileno(stdin),_O_BINARY); _setmode(_fileno(stdout),_O_BINARY);
    assert(argc==2); output=argv[1]; memset(memory,0xa5,sizeof(memory));
    ddr_loader_main(); return 1;
}
'''
(out/'loader_test.c').write_text(harness)
env=os.environ.copy(); env['PATH']='C:/msys64/ucrt64/bin;'+env['PATH']
command=['C:/msys64/ucrt64/bin/gcc.exe','-std=c11','-O3','-Wall','-Wextra',
    '-I',str(startup),'-I',str(build),str(out/'loader_test.c'),'-o',str(out/'loader_test.exe')]
p=subprocess.run(command,capture_output=True,text=True,env=env,timeout=60)
(out/'compile.log').write_text(p.stdout+p.stderr); assert p.returncode==0,p.stderr
frames=[ddr_frame(CMD_WRITE,address+n,image[n:n+1024]) for n in range(0,len(image),1024)]
run=ddr_frame(CMD_RUN)
cases=[]
def execute(name,data,success,acks,nacks):
    target=out/(name+'.bin')
    p=subprocess.run([str(out/'loader_test.exe'),str(target)],input=data,capture_output=True,env=env,timeout=15)
    (out/(name+'.uart')).write_bytes(p.stdout+p.stderr)
    assert p.returncode==(0 if success else 7),(name,p.returncode,p.stderr)
    wire=p.stdout.replace(b'DDR_LOADER_READY\r\n',b'').replace(b'APP_DDR_LOAD_OK CRC_OK entry=84300000\r\n',b'')
    assert wire.count(b'\x79')==acks and wire.count(b'\x1f')==nacks,(name,p.stdout)
    assert (b'APP_DDR_LOAD_OK' in p.stdout)==success
    if success: assert target.read_bytes()==image
    else: assert not target.exists()
    cases.append(name)
execute('valid_complete',b''.join(frames)+run,True,len(frames)+1,0)
execute('duplicate_write',frames[0]+b''.join(frames)+run,True,len(frames)+2,0)
bad=bytearray(frames[0]); bad[-1]^=1
execute('bad_packet_crc_then_retry',bytes(bad)+b''.join(frames)+run,True,len(frames)+1,1)
invalid=[ddr_frame(CMD_WRITE,address-1,b'x'),ddr_frame(CMD_WRITE,address+len(image),b'x'),
    ddr_frame(CMD_WRITE,0x10000000,b'bad'),ddr_frame(CMD_WRITE,address,b'')]
execute('range_reject_then_recover',b''.join(invalid)+b''.join(frames)+run,True,len(frames)+1,len(invalid))
corrupt=bytes([image[0]^1])+image[1:1024]
execute('whole_image_crc_blocks_run',b''.join([ddr_frame(CMD_WRITE,address,corrupt)]+frames[1:])+run,False,len(frames),1)
execute('incomplete_image_blocks_run',frames[0]+run,False,1,1)
execute('ping_and_resync',b'noiseXnoise'+ddr_frame(CMD_PING)+b''.join(frames)+run,True,len(frames)+2,0)
rejected=0
mutations=[blob[:10],blob[:-1],blob+b'x']
for index in (0,8,12,16,20,24,28,len(blob)-1):
    changed=bytearray(blob); changed[index]^=0xff; mutations.append(bytes(changed))
for value in mutations:
    try: parse_bundle(value)
    except ValueError: rejected+=1
    else: raise AssertionError('malformed host bundle accepted')
result=dict(status='PASS',production_parser_cases=cases,malformed_bundles_rejected=rejected,
    scope='Production C loader with host UART/memory adapters; no FPGA score or RTL simulation',
    application_bytes=len(image),application_sha256=hashlib.sha256(image).hexdigest(),
    source_sha256=hashlib.sha256((startup/'ddr_loader.c').read_bytes()).hexdigest())
(out/'RESULT.json').write_text(json.dumps(result,indent=2))
print('DDR_DOWNLOAD_HOST_PASS cases='+str(len(cases))+' malformed_bundles='+str(rejected))
