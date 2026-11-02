"""Collect finished HDMI diagnostics over read-only SCP and verify original hashes."""
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

REPO=Path(__file__).resolve().parents[2]
BASE=Path('A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_video_r1')
TRANSPORT=BASE/'board_health_20261102'
STAGING=BASE/'hdmi_board_archive_20261102'
OUT=REPO/'evidence/C10_RC2_HDMI_BOARD_20261102'
def read(p):return json.loads(Path(p).read_text(encoding='utf-8-sig'))
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()

def main():
 STAGING.mkdir(exist_ok=False)
 OUT.mkdir(exist_ok=False)
 index=[]
 def copy(source,relative):
  source=Path(source);target=OUT/relative
  target.parent.mkdir(parents=True,exist_ok=True)
  shutil.copy2(source,target)
  assert sha(source)==sha(target)
  index.append(dict(file=relative,source=str(source),bytes=target.stat().st_size,sha256=sha(target)))
 labels=['hdmi_colorbar_preflight_r1','hdmi_colorbar_send_r1','hdmi_osd_uart_r1','hdmi_video_snapshot_r1']
 for label in labels:
  folder=TRANSPORT/label;row=read(folder/'TRANSPORT.json')
  assert row['exit_code']==0 and row['status']=='FINISHED'
  assert sha(row['source'])==row['source_sha256']
  for name in ['stdout','stderr']:assert sha(folder/name)==row[name+'_sha256']
  for name in ['TRANSPORT.json','stdout','stderr']:copy(folder/name,'raw/transport/'+label+'/'+name)
  copy(row['source'],'raw/control/'+label+'.py')
 scp=shutil.which('scp') or str(Path(os.environ['SystemRoot'])/'Sysnative/OpenSSH/scp.exe')
 for label,remote in [('colorbar','rc2_hdmi_colorbar_20261102_r1'),('osd','rc2_hdmi_osd_20261102_r1'),('video_snapshot','rc2_video_snapshot_20261102_r1')]:
  command=[scp,'-i',str(Path.home()/'.ssh/id_ed25519_a800'),'-o','IdentitiesOnly=yes','-o','BatchMode=yes',
    '-o','StrictHostKeyChecking=yes','-o','ConnectTimeout=8','-r',
    'xj_desktop@xiaojun.tail1d9244.ts.net:C:/Users/xj_desktop/'+remote,str(STAGING)]
  run=subprocess.run(command,capture_output=True,timeout=40)
  assert run.returncode==0,run.stderr.decode('utf-8',errors='replace')
  folder=STAGING/remote;row=read(folder/'RESULT.json')
  for item in row['files']:
   path=folder/item['path']
   assert path.is_file() and sha(path)==item['sha256'] and path.stat().st_size==item['bytes']
  for path in folder.iterdir():
   assert path.is_file(),'Unexpected recursive board artifact'
   copy(path,'raw/'+label+'/'+path.name)
 for directory,names in [('hdmi_osd_diagnostic_r1',['RESULT.json','STEPS.json','firmware.log','image.log','compile.log','run.log','run.do','qualification.done','start.S','link.ld','diagnostic.c','tb_hdmi_osd_diagnostic.sv','diagnostic.bin']),
   ('hdmi_video_probe_r1',['BUILD.json','build0.log','build1.log','start.S','link.ld','hdmi_video_probe.c','hdmi_osd_diagnostic.c','probe.bin'])]:
  for name in names:copy(BASE/directory/name,'raw/offline/'+directory+'/'+name)
 facts={}
 for name in ['colorbar','osd','video_snapshot']:facts[name]=read(OUT/'raw'/name/'RESULT.json')
 assert facts['colorbar']['submitted_frames']==600 and facts['colorbar']['submitted_datagrams']==790200
 assert facts['osd']['status']=='PASS_REAL_CPU_MMIO_PIXEL_FRAME_COMMIT_ACK_ONLY_PICTURE_PENDING'
 assert facts['video_snapshot']['matches']==8 and facts['video_snapshot']['total']==72
 row=dict(status='ARCHIVED_SHA_VERIFIED_SEPARATE_SUCCESS_AND_FAILURE',at=datetime.now().astimezone().isoformat(),files=index,
  physical_observations=[dict(source='User message in current conversation after colorbar submission',result='Monitor powered but black'),
   dict(source='User supplied photograph and reply after OSD firmware execution',result='Visible bright green rectangular frame on black; confirms actual OSD HDMI picture, not full RGB/video/continuous-stability qualification',
        raw_photo='Conversation image only; no local original bytes available for SHA, no synthetic hash assigned')],
  board_actions_by_collector=0,scp='Read-only transfer of three completed exact experiment directories; remote originals retained')
 (OUT/'RAW_INDEX.json').write_text(json.dumps(row,indent=2)+'\n',encoding='utf-8')
 print(json.dumps(dict(status=row['status'],files=len(index),output=str(OUT)),indent=2))

if __name__=='__main__':main()
