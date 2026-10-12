"""Create a relocatable working copy without changing the verified archive."""
from pathlib import Path
import argparse,shutil,hashlib,json
p=argparse.ArgumentParser();p.add_argument('destination',type=Path);a=p.parse_args()
release=Path(__file__).resolve().parents[1];dst=a.destination.resolve()
if dst.exists():raise SystemExit('Destination must not exist; choose a new working directory.')
source=release/'project'
for rel,h in json.loads((source/'source_sha256.json').read_text()).items():
 assert hashlib.sha256((source/rel).read_bytes()).hexdigest()==h,rel
shutil.copytree(source,dst)
top=dst/'snapshot/source/colorbar2hdmi_ddr_test.sv'
old='E:/PDS_CPU/handoff_20261009/validation/soc_system_timing_20261011/S30_CURRENT_SOC_L2_V1/snapshot/source/soc/boot_image.memh'
before=top.read_bytes();assert before.count(old.encode())==1
top.write_bytes(before.replace(old.encode(),(dst/'snapshot/source/soc/boot_image.memh').as_posix().encode()))
for name in ['run_synth.tcl','run_physical_normal.tcl']:
 f=dst/name;f.write_bytes(f.read_bytes().replace(b'E:/PDS_CPU/L2_R17_COMBINED_SYNTH',dst.as_posix().encode()))
record={'source_release':'v0.3.0-s30-standard-l2-r17','destination':str(dst),'changes':'One BOOT_INIT_FILE pathname in top; working paths in two Tcl scripts. RTL logic and boot bytes unchanged. New synthesis/route results require independent qualification.',
 'top_before_sha256':hashlib.sha256(before).hexdigest(),'top_after_sha256':hashlib.sha256(top.read_bytes()).hexdigest(),
 'boot_sha256':hashlib.sha256((dst/'snapshot/source/soc/boot_image.memh').read_bytes()).hexdigest()}
(dst/'RELOCATION.json').write_text(json.dumps(record,indent=2)+'\n')
print(dst/'S30_L2_R17_COMBINED.pds')
