"""Host service contract tests; fake MMIO is explicitly not RTL inference evidence."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

root=Path(__file__).resolve().parents[2]
out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=False)
sw=root/'designs/v0.6.0-d750-175-camera-touch-integration/software'
source=sw/'npu_service.c'
text=source.read_text()
def replace_function(name,body):
    global text
    start=text.index('static inline '+('uint32_t' if name=='npu_read' else 'void')+' '+name+'(')
    end=text.index('\n}',start)+2
    text=text[:start]+body+text[end:]
replace_function('npu_read','static inline uint32_t npu_read(uint32_t offset) { return host_read(offset); }')
replace_function('npu_write','static inline void npu_write(uint32_t offset,uint32_t value) { host_write(offset,value); }')
text,count=re.subn(r'__asm__ volatile\("fence iorw,\s*iorw" ::: "memory"\);','/* host test: no RISC-V fence emulation */',text)
if count!=2 or '__asm__' in text: raise RuntimeError('unexpected service structure')
(out/'npu_service_host.c').write_text(text)
stubs={
    'FreeRTOS.h':'#include <stdint.h>\n#include <stddef.h>\n#define pdMS_TO_TICKS(x) (x)\n',
    'task.h':'void vTaskDelay(unsigned);void vTaskDelete(void*);\n',
    'console.h':'void console_puts(const char*);void console_puthex32(unsigned);void console_lock(void);void console_unlock(void);\n',
    'soc.h':'#include <stdint.h>\nextern uint32_t mock_irq;\n#define SOC_IRQ_NPU 4\n#define SOC_IRQ_CLEAR mock_irq\n#define SOC_IRQ_EOI mock_irq\nuint32_t host_read(uint32_t);void host_write(uint32_t,uint32_t);\n'}
for name,body in stubs.items():(out/name).write_text(body)
command=['gcc','-std=c11','-O2','-Wall','-Wextra','-Werror','-I'+str(out),'-I'+str(sw),'-I'+str(root/'tests/c10_payload_host/include'),str(out/'npu_service_host.c'),str(root/'tests/c10_payload_host/test_npu_modes.c'),'-o',str(out/'test')]
subprocess.run(command,check=True)
cases=['GOLDEN_TEST','CRC_BLOCKS_START','HARDWARE_STATUS_ERROR','TIMEOUT','INFERENCE_NON_GOLDEN_RESULTS','GOLDEN_REJECTS_NON_GOLDEN']
rows=[]
with (out/'run.log').open('w') as stream:
    for i,name in enumerate(cases):
        result=subprocess.run([str(out/'test'),str(i)],capture_output=True,text=True,timeout=5)
        stream.write(result.stdout+result.stderr)
        rows.append({'case':name,'exit_code':result.returncode,'stdout':result.stdout.strip()})
record={'status':'PASS' if all(r['exit_code']==0 for r in rows) else 'FAIL','scope':'HOST_UNIT_FAKE_MMIO_NOT_RTL_DYNAMIC_INFERENCE_NOT_BOARD',
        'cases':rows,'transform':'Only MMIO access functions/fences replaced with host callbacks; remaining service compiled unchanged',
        'sha256':{str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in [source,sw/'npu_service.h',sw/'graph74.h',root/'tests/c10_payload_host/test_npu_modes.c',out/'npu_service_host.c',out/'test']}}
(out/'RESULT.json').write_text(json.dumps(record,indent=2)+'\n')
print(json.dumps(record,indent=2))
sys.exit(0 if record['status']=='PASS' else 1)
