"""Read-only verification of V2's frozen inputs and local gate evidence."""
from pathlib import Path
import hashlib,json,xml.etree.ElementTree as ET
r=Path(__file__).resolve().parents[2];e=r/'npu/evidence'
manifest=json.loads((e/'DELIVERY_INPUT_SHA256.json').read_text())
drift=[f for f,h in manifest.items() if not (r/f).is_file() or hashlib.sha256((r/f).read_bytes()).hexdigest()!=h]
reg=json.loads((e/'REGRESSION.json').read_text())
pds=json.loads((r/'npu/project_compile/RESULT.json').read_text(encoding='utf-8-sig'))
assert not drift,drift
assert reg['passed'] and len(reg['tests'])==7
assert pds['passed'] and not pds['synthesis'] and not pds['place_route']
parent=Path('E:/PDS_CPU/S30_R17_NPU_SUBSYSTEM_V1')
assert all(hashlib.sha256((parent/f).read_bytes()).hexdigest()==h for f,h in json.loads((e/'PARENT_HASHES.json').read_text()).items())
inputs=[x.attrib['file'] for x in ET.parse(r/'S30_R17_NPU_SOC_V2.pds').findall('.//members[@category="design_set"]//item[@type="FILE"]')]
assert len(inputs)==149 and len(set(inputs))==149 and all((r/f).is_file() for f in inputs)
assert not any('/pf26/vendor/' in f or f.endswith('/npu_soc_mmio.sv') for f in inputs)
print(json.dumps(dict(passed=True,frozen_files=len(manifest),tests=7,pds_compile=True,synthesis=False,place_route=False,board=False),indent=2))
