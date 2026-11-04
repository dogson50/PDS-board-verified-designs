"""Full74 with real RGB565 video writes, pinned DDR frame and strict new oracles."""
import argparse
from pathlib import Path
import re
import shutil
import traceback

import i10c_p237_video_address as board

q, c = board.q, board.c
OUT = board.BASE / 'P238_RGB565_FULL74_R2'
SIM = q.P125 / 'analysis/P238_RGB565_FULL74_R2'
PARENT = q.P125 / 'analysis/P229_SELECTED_NPU_FULL74_R1'
ORACLE = board.parent.ROOT / 'oracle_r2'


def fixture(text):
    text = q.one(text, ' input wire clk,ddr_clk,video_clk,rst_n,input wire video_enable,',
        ' input wire clk,ddr_clk,video_clk,npu_clk,rst_n,input wire video_enable,\n'
        ' input wire video_acquire,output wire video_valid_o,output wire[31:0]video_base_o,')
    start = text.index(' function automatic[31:0]video_word(')
    stop = text.index(' wire video_valid,', start) if ' wire video_valid,' in text[start:] else -1
    # Replace only the two pixel declarations, leaving the strict video observer intact.
    old = ''' function automatic[31:0]video_word(input integer idx);video_word=32'h5a000000^idx;endfunction
 wire[31:0]video_pixel=video_word((vy-25)*1280+vx);
 wire[31:0]video_out;'''
    new = ''' reg[7:0]camera_input[0:1843199];
 initial begin
  string path;integer fd,n;
  if(!$value$plusargs("CAMERA565=%s",path))$fatal(1,"missing RGB565 video source");
  fd=$fopen(path,"rb");n=$fread(camera_input,fd);$fclose(fd);
  if(n!=1843200)$fatal(1,"RGB565 camera input length");
 end
 function automatic[15:0]video_word(input integer idx);
  if(idx<0||idx>=921600)return 0;
  return {camera_input[idx*2+1],camera_input[idx*2]};
 endfunction
 wire[15:0]video_pixel=video_word((vy-25)*1280+vx);
 wire[15:0]video_out;'''
    text = q.one(text, old, new)
    for old, new in [('11059199', '5529599'), ('11059200', '5529600'),
                     ('3686400', '1843200'), ('video_pixels*4', 'video_pixels*2'),
                     ('.W0_DATAWIDTH(32)', '.W0_DATAWIDTH(16)'), ('.R0_DATAWIDTH(32)', '.R0_DATAWIDTH(16)'),
                     ('.I_W0_buf(8\'d1)', '.I_W0_buf(video_write_bank)'),
                     ('.I_R0_buf(8\'d0)', '.I_R0_buf(video_display_bank)')]:
        assert old in text, old
        text = text.replace(old, new)
    marker = ' DMA4DDR_ctrl_v1 #('
    lease = ''' wire video_frame_done,video_frame_error,lease_error;
 wire[7:0]video_frame_bank,video_write_bank,video_display_bank;
 wire[31:0]lease_frames;
 p232_video_lease lease(.ui_clk(clk),.ui_rst_n(rst_n),.npu_clk,.npu_rst_n(rst_n),
  .frame_done_i(video_frame_done),.frame_error_i(video_frame_error),.frame_bank_i(video_frame_bank),
  .acquire_i(video_acquire),.write_bank_o(video_write_bank),.display_bank_o(video_display_bank),
  .valid_o(video_valid_o),.base_o(video_base_o),.frames_o(lease_frames),.error_o(lease_error));
 longint camera_read_bytes=0;
 always@(posedge clk)if(rst_n)begin
  if(lease_error)$fatal(1,"RGB565 video lease error");
  if(nr_req_o&&nr_grant_i&&nr_addr_o<32'h03000000)begin
   if(!lease.grant||nr_addr_o[25:24]!=lease.pinned_bank||
      nr_addr_o[23:0]+nr_beats_o*32>1843200)$fatal(1,"RGB565 NPU read outside pinned video bank");
   camera_read_bytes+=nr_beats_o*32;
  end
 end
 final if(camera_read_bytes!=921600)$fatal(1,"RGB565 actual video DDR read coverage %0d",camera_read_bytes);
 final $display("RGB565_LIVE_VIDEO source_read_bytes=%0d completed_frames=%0d pinned_bank=%0d",camera_read_bytes,lease_frames,lease.pinned_bank);
'''
    text = q.one(text, marker, lease + marker)
    text = q.one(text, ' .I_ui_clk(clk),',
        ' .O_VIDEO_frame_done(video_frame_done),.O_VIDEO_frame_error(video_frame_error),.O_VIDEO_frame_bank(video_frame_bank),\n .I_ui_clk(clk),')
    return text


def bench(text, post):
    text = q.one(text, ' p125_graph74_cpu_endpoint ep(',
        ' wire video_acquire,video_valid;wire[31:0]video_base;\n'
        ' p125_graph74_cpu_endpoint #(.VIDEO_RGB565(1)) ep(\n .video_base_i(video_base),.video_valid_i(video_valid),.video_acquire_o(video_acquire),')
    text = q.one(text, '.clk(ui_clk),.ddr_clk(ddr_clk),.video_clk(video_clk),.video_enable',
        '.npu_clk(clk),.video_acquire,.video_valid_o(video_valid),.video_base_o(video_base),\n  .clk(ui_clk),.ddr_clk(ddr_clk),.video_clk(video_clk),.video_enable')
    start = text.index('  if(!ep.post_done||ep.post.position_count_r')
    stop = text.index('  if(first_feed[1]<0', start)
    checks = ('  if(!ep.post_done||ep.post.position_count_r!=8400||ep.post.total_candidates_r!=' + str(post['candidates']) +
        '||ep.post.nms_kept_r!=' + str(post['kept']) + '||ep.post.nms_pairs_r!=' + str(post['pairs']) +
        '||ep.post.nms_signature_r!=' + str(post['signature']) + '||ep.post.checksum_r!=' + str(post['checksum']) +
        ')$fatal(1,"RGB565 real postprocessing accounting failed");\n')
    for i, d in enumerate(post['detections']):
        values = [d['anchor'], d['cls'], d['score'], d['y2'], d['x2'], d['y1'], d['x1']]
        checks += '  if(ep.post.det_record(' + str(i) + ')!=={' + ','.join(f"{w}'d{v}" for w,v in zip([32,8,16,32,32,32,32],values)) + '})$fatal(1,"RGB565 post detection ' + str(i) + ' failed");\n'
    text = text[:start] + checks + text[stop:]
    assert post['kept'] == 4
    return text


def firmware(text, post):
    start = text.index(' if(rd(0x604)')
    stop = text.index(' unsigned elapsed=', start)
    checks = ''
    for a, k in [(0x604,'positions'),(0x674,'pre_nms'),(0x678,'candidates'),(0x67c,'checksum'),
                 (0x680,'kept'),(0x69c,'pairs'),(0x6a0,'signature')]:
        checks += f' if(rd(0x{a:x})!={post[k]}u)fail(0x{a:x});\n'
    for i, d in enumerate(post['detections']):
        checks += f' wr(0x650,{i});\n'
        for a, v in zip([0x684,0x688,0x68c,0x690,0x694,0x698],
            [d['x1'],d['y1'],d['x2'],d['y2'],(d['cls']<<16)|d['score'],d['anchor']]):
            checks += f' if(rd(0x{a:x})!={v}u)fail(0x{0x800+i*32+a-0x684:x});\n'
    return text[:start] + checks + text[stop:]


def prepare():
    board.verify()
    oracle = q.read(ORACLE / 'ORACLE.json')
    assert oracle['passed'] and oracle['control_all_74_raw_quant_activated_post_byte_identical']
    for name, digest in oracle['files'].items():assert q.sha(ORACLE / name) == digest
    assert not OUT.exists() and not SIM.exists()
    OUT.mkdir();SIM.mkdir()
    parent = q.read(PARENT / 'INPUT_MANIFEST.json')
    compiled = {p.name:p for p in board.parent.old.retained.assembly.production.compiled(board.BUILD).values()}
    inputs, changes = [], []
    for row in parent['inputs']:
        source = q.windows_path(row['path'])
        assert q.sha(source) == row['sha256'], source
        chosen = compiled.get(source.name,source) if row['role'] in ['rtl','physical_clock_rtl'] else source
        target = SIM / row['role'] / source.name
        target.parent.mkdir(exist_ok=True)
        shutil.copyfile(chosen,target)
        if source.name == 'tb_graph74.sv':target.write_text(bench(source.read_text(),oracle['post']),encoding='ascii')
        elif source.name == 'shared_dma_fixture.sv':target.write_text(fixture(source.read_text()),encoding='ascii')
        elif source.name == 'graph74_main.c':target.write_text(firmware(source.read_text(),oracle['post']),encoding='ascii')
        elif row['role'] == 'model':
            lines = [line for line in source.read_text().splitlines() if not 0x02800000 <= int(line.split()[0],16) < 0x02800000+2764800]
            target.write_text('\n'.join(lines)+'\n',encoding='ascii')
        digest = q.sha(target)
        inputs.append(dict(role=row['role'],path=q.linux_path(target),sha256=digest,selected_from=str(chosen)))
        if digest != row['sha256']:changes.append(dict(file=source.name,sha256=digest,parent_sha256=row['sha256']))
    extra = board.BUILD / 'snapshot/npu_c10/p232_board_video.sv'
    target = SIM / 'rtl' / extra.name;shutil.copyfile(extra,target)
    inputs.append(dict(role='rtl',path=q.linux_path(target),sha256=q.sha(target),selected_from=str(extra)))
    for p in [board.BUILD/'INPUT_MANIFEST.json',ORACLE/'ORACLE.json',Path(__file__)]:
        target = SIM / 'provenance' / ('p238_'+p.name);shutil.copyfile(p,target)
        inputs.append(dict(role='provenance',path=q.linux_path(target),sha256=q.sha(target),selected_from=str(p)))
    runner = (PARENT / 'runner.py').read_text()
    marker = 'exec(compile(source, str(__file__), "exec"), globals())'
    addon = '''oracle_root=Path(batch['RGB565_oracle_directory'])
for name,digest in batch['RGB565_oracle_files'].items():
 assert hashlib.sha256((oracle_root/name).read_bytes()).hexdigest()==digest,name
replace_once("oracle_root=R.parent/'P124_ROLLING_POOL/data';oracle=read(oracle_root/'RAW_ORACLE.json')", "oracle_root=Path(batch['RGB565_oracle_directory']);oracle=read(oracle_root/'ORACLE.json')")
replace_once("ref=R.parent/'P02_UPSTREAM/results/connected_reference.bin';", "ref=oracle_root/'connected_reference.bin';")
replace_once("oracle_root/'RAW_ORACLE.json',R.parent/'P02_UPSTREAM/results/connected_post_reference.json'", "oracle_root/'ORACLE.json',oracle_root/'connected_post_reference.json',oracle_root/'camera565.bin'")
'''
    addon += 'replace_once(' + repr('f\'+DATA={R/"data/ingress"}\'') + ', ' + repr('f\'+DATA={oracle_root}\',f\'+CAMERA565={oracle_root/"camera565.bin"}\'') + ')\n'
    runner = q.one(runner,marker,addon+'\n'+marker)
    compile(runner, str(SIM/'runner.py'), 'exec')
    (SIM / 'runner.py').write_text(runner,encoding='ascii')
    manifest = dict(parent)
    manifest.update(timestamp=q.now(),variant=SIM.name.lower(),inputs=inputs,runner_sha256=q.sha(SIM/'runner.py'),
        performance_cycles_max=5996172,RGB565_oracle_directory=q.linux_path(ORACLE),
        RGB565_oracle_files={**oracle['files'],'ORACLE.json':q.sha(ORACLE/'ORACLE.json')},
        RGB565_live_video_actual_DDR=True,RGB24_old_full74_not_reused=True,
        system_manifest=board.parent.record(board.BUILD/'INPUT_MANIFEST.json'))
    q.save(SIM/'INPUT_MANIFEST.json',manifest)
    q.save(OUT/'PREPARED.json',dict(timestamp=q.now(),manifest=board.parent.record(SIM/'INPUT_MANIFEST.json'),
        driver_sha256=q.sha(Path(__file__)),changes=changes,physical=False,promoted=False))
    verify()
    print(dict(prepared=str(SIM),changed=len(changes)),flush=True)


def verify():
    board.verify()
    binding=q.read(OUT/'PREPARED.json');m=q.read(SIM/'INPUT_MANIFEST.json')
    assert binding['driver_sha256']==q.sha(Path(__file__))
    assert binding['manifest']['sha256']==q.sha(SIM/'INPUT_MANIFEST.json')
    assert m['runner_sha256']==q.sha(SIM/'runner.py')
    for row in m['inputs']:assert q.sha(q.windows_path(row['path']))==row['sha256'],row['path']
    for name,digest in m['RGB565_oracle_files'].items():assert q.sha(ORACLE/name)==digest
    assert m['system_manifest']['sha256']==q.sha(board.BUILD/'INPUT_MANIFEST.json')
    return m


def run():
    verify()
    assert not (OUT/'PROCESS.json').exists()
    with c.serial_lease(simulation=True):
        result=c.run(['wsl.exe','-d',c.contract()['wsl_distribution'],'--','python3',q.linux_path(SIM/'runner.py'),
            '--input-manifest',q.linux_path(SIM/'INPUT_MANIFEST.json')],SIM,OUT/'launcher.log',timeout=10800)
    q.save(OUT/'PROCESS.json',result)
    assert result['exit_code']==0,(OUT/'launcher.log').read_text(errors='replace')[-6000:]
    review()


def review():
    m=verify();identity=q.sha(SIM/'INPUT_MANIFEST.json')
    found=[p for p in (q.P125/'results').glob('*_graph74_'+m['variant']+'/RESULT.json')
           if q.read(p).get('prepared_source_manifest_sha256')==identity]
    assert len(found)==1,found
    path=found[0];r=q.read(path)
    assert r['CPU74_nominal_function_pass']
    measurement=r['measurements'][0]
    for key,val in dict(ops=74,conv=63,raw32=15097600,useful=4371456000,peak=1024,detections=4,verified_bytes=17555200).items():
        assert measurement[key]==val,(key,measurement.get(key))
    text=(path.parent/'nominal.log').read_text()
    assert 'RGB565_LIVE_VIDEO source_read_bytes=921600' in text
    assert 'video_underflows=0' in text
    for row in m['inputs']:
        if row['role'] not in ['physical_clock_rtl','provenance']:assert r['source_sha256'][row['path']]==row['sha256']
    for row in r['runs']:assert row['exit_code']==0 and q.sha(path.parent/row['log'])==row['sha256']
    q.save(OUT/'FULL74_REVIEW.json',dict(timestamp=q.now(),function_pass=True,
        performance_pass=measurement['cycles']<=m['performance_cycles_max'],
        source_manifest=board.parent.record(SIM/'INPUT_MANIFEST.json'),system_manifest=m['system_manifest'],
        result=board.parent.record(path),measurements=measurement,RGB565_actual_video_DDR=True,
        post_oracle=board.parent.record(ORACLE/'connected_post_reference.json'),
        physical=False,timing_qualified=False,face_accuracy_qualified=False))
    print(dict(function_pass=True,NPU_cycles=measurement['cycles'],hardware_cycles=measurement['hardware_cycles']),flush=True)


if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('action',choices=['prepare','verify','run','review'])
    args=ap.parse_args()
    try:globals()[args.action]()
    except Exception:
        if OUT.exists():q.save(OUT/(args.action+'_FAILURE.json'),dict(timestamp=q.now(),traceback=traceback.format_exc()))
        raise
