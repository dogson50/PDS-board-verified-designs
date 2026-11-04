"""Isolated four-clock/full74 study. Does not change selected RTL or release.

The AXI RAM is NOT a vendor DDR controller or a board-calibrated DRAM model.
Keep its native clock fixed125; preserve the original delay/stall policy.
"""
import argparse, hashlib, json, os, re, shutil, subprocess, sys
from pathlib import Path
import npu_cpu_plan_stage1 as p
from npu_post_math_screen import execute

BASE=p.P125/'analysis/RESOURCE_S41_CPU125_FULL74_R6'
OUT=p.ROUND/'S42_DDR_SERVICE_REALISM_R1'
SIM=p.P125/'analysis/RESOURCE_S42_DDR_SERVICE_REALISM_R1'

def one(s,a,b):
    assert s.count(a)==1,(a,s.count(a))
    return s.replace(a,b,1)

def fixture(s):
    s=one(s,'input wire clk,rst_n,input wire inject_read_error,inject_write_error,',
          'input wire clk,ddr_clk,video_clk,rst_n,input wire video_enable,\n input wire inject_read_error,inject_write_error,')
    # Keep the original RAM-facing names. The real DMA drives the bridge source.
    a=s.index(' .M_AXI_AWID('); b=s.index('\n\n function automatic integer memory_index',a)
    chunk=s[a:b]
    signals=['awid','awaddr','awlen','awsize','awburst','awvalid','awready','wdata','wstrb','wlast','wvalid','wready',
             'bresp','bvalid','bready','arid','araddr','arlen','arsize','arburst','arvalid','arready','rdata','rresp','rlast','rvalid','rready']
    for name in signals: chunk=chunk.replace('('+name+')','(s_'+name+')')
    chunk=one(chunk,".M_AXI_BID(8'd0)",'.M_AXI_BID(s_bid)')
    chunk=one(chunk,".M_AXI_RID(8'd0)",'.M_AXI_RID(s_rid)')
    s=s[:a]+chunk+s[b:]
    decl='''
 wire[29:0]s_awaddr,s_araddr;wire[7:0]s_awid,s_arid,s_bid,s_rid,s_awlen,s_arlen;
 wire[2:0]s_awsize,s_arsize;wire[1:0]s_awburst,s_arburst,s_bresp,s_rresp;
 wire s_awvalid,s_awready,s_wvalid,s_wready,s_wlast,s_bvalid,s_bready;
 wire s_arvalid,s_arready,s_rvalid,s_rready,s_rlast;
 wire[255:0]s_wdata,s_rdata;wire[31:0]s_wstrb;
 reg[7:0]bid=0,rid=0;wire cdc_source_error,cdc_destination_error;
 axi32_async_cdc #(.ADDR_WIDTH(30),.DATA_WIDTH(256),.ID_WIDTH(8),.FIFO_ADDR_WIDTH(3)) ddr_cdc(
 .s_clk_i(clk),.m_clk_i(ddr_clk),.common_rst_i(!rst_n),
'''
    names={'awvalid','awaddr','awid','awlen','awsize','awburst','wvalid','wdata','wstrb','wlast','arvalid','araddr','arid','arlen','arsize','arburst','bready','rready'}
    for name in signals+['bid','rid']:
        srcdir,dstdir=('i','o') if name in names else ('o','i')
        decl+=f' .s_{name}_{srcdir}(s_{name}),.m_{name}_{dstdir}({name}),\n'
    for ch in ['aw','ar']:
        for name,width in [('lock',1),('cache',4),('prot',3),('qos',4),('region',4)]:
            decl+=f" .s_{ch}{name}_i({width}'d0),.m_{ch}{name}_o(),\n"
    decl+=' .s_protocol_error_o(cdc_source_error),.m_protocol_error_o(cdc_destination_error));\n'
    s=one(s,' wire [29:0] awaddr,araddr;',decl+' wire [29:0] awaddr,araddr;')
    # Actual720p60 W0/R0, same32bit format and 80-beat half-line bursts as SoC.
    s=one(s,'.ENABLE_NPU(1),.ENABLE_VSYNC(0),','.ENABLE_NPU(1),.ENABLE_VSYNC(1),')
    s=one(s,'.ENABLE_W0(0),.ENABLE_W3(0),.ENABLE_R0(0),','.ENABLE_W0(1),.ENABLE_W3(0),.ENABLE_R0(1),')
    s=one(s,'.W1_BUFDEPTH(256),', '''.W0_DATAWIDTH(32),.W0_XSIZE(1280),.W0_XSTRIDE(1280),.W0_YSIZE(720),.W0_XDIV(2),.W0_BUFSIZE(3),.W0_BASEADDR(30'd0),
  .R0_DATAWIDTH(32),.R0_XSIZE(1280),.R0_XSTRIDE(1280),.R0_YSIZE(720),.R0_XDIV(2),.R0_BUFSIZE(3),.R0_BASEADDR(30'd0),
  .W1_BUFDEPTH(256),''')
    replacements={'I_W0_en':'video_enable','I_W0_wclk':'video_clk','I_W0_tuser':'video_sync','I_W0_tvalid':'video_active',
      'I_W0_tdata':'video_pixel','I_W0_tlast':'video_last','I_W0_buf':"8'd1",'I_R0_en':'video_sync',
      'I_R0sync_en':"1'b0",'I_R0_rclk':'video_clk','I_R0_tready':'video_read_active','I_R0_buf':"8'd0"}
    for port,val in replacements.items():s=one(s,f'.{port}(32\'d0)',f'.{port}({val})')
    for port,val in [('O_R0_tdata','video_out'),('O_R0_tvalid','video_valid'),('O_R0_tuser','video_user'),('O_R0_tlast','video_out_last')]:s=one(s,f'.{port}()',f'.{port}({val})')
    video='''
 // Verification traffic only: actual video FIFO clients and strict frame
 // commit; buffer1 is written with a repeating coordinate pattern. Camera,
 // display pipeline and rotating triple-buffer management are not modeled.
 integer vx=0,vy=0,video_frames=0;longint video_pixels=0,video_underflows=0;
 wire video_sync=video_enable&&vy<5;
 wire video_active=video_enable&&vy>=25&&vy<745&&vx<1280;
 // Actual R0 requires a committed W0 frame. Warm up one camera frame,
 // then release CPU boot; its upload finishes after display prefetch starts.
 wire video_read_active=video_active&&video_frames>0;
 wire video_last=video_active&&vx==1279;
 function automatic[31:0]video_word(input integer idx);video_word=32'h5a000000^idx;endfunction
 wire[31:0]video_pixel=video_word((vy-25)*1280+vx);
 wire[31:0]video_out;wire video_valid,video_user,video_out_last;
 reg[7:0]video_mem[0:11059199];reg wvideo=0,rvideo=0;
 function automatic integer video_index(input[29:0]a);
  // Actual DMA uses {8bit_buffer,24bit_offset}: buffers are16MiB apart,
  // while the independent sparse backing store holds only three real frames.
  if(a>=30'h03000000||a[23:0]>=3686400)$fatal(1,"VIDEO_ADDRESS_RANGE %h",a);
  video_index=int'(a[25:24])*3686400+int'(a[23:0]);
 endfunction
 initial for(integer z=0;z<11059200;z++)video_mem[z]=video_word((z%3686400)/4)[(z%4)*8+:8];
 always@(posedge video_clk)begin
  if(!rst_n)begin vx<=0;vy<=0;video_frames<=0;video_pixels<=0;video_underflows<=0;end
  else begin
   if(vx==1649)begin vx<=0;vy<=(vy==749)?0:vy+1;if(vy==749)video_frames<=video_frames+1;end else vx<=vx+1;
   if(video_read_active)begin
    if(!video_valid)begin video_underflows<=video_underflows+1;$fatal(1,"VIDEO_UNDERFLOW x=%0d y=%0d",vx,vy);end
    if(video_out!==video_pixel||video_user!==(vx==0&&vy==25)||video_out_last!==(vx==1279))
      $fatal(1,"VIDEO_ORACLE x=%0d y=%0d got=%h want=%h user=%b last=%b",vx,vy,video_out,video_pixel,video_user,video_out_last);
    video_pixels<=video_pixels+1;
   end
  end
 end
 always@(posedge clk)if(rst_n&&cdc_source_error)$fatal(1,"DDR_CDC_SOURCE_PROTOCOL");
 always@(posedge ddr_clk)if(rst_n&&cdc_destination_error)$fatal(1,"DDR_CDC_DESTINATION_PROTOCOL");
 always@(posedge video_clk)if(rst_n&&video_enable&&u_ddr.g_w0_enabled.u_W0FIFO_VIDEO.w0fifo_wen&&u_ddr.g_w0_enabled.u_W0FIFO_VIDEO.O_W0_full)
   $fatal(1,"VIDEO_WRITE_FIFO_OVERFLOW");
 longint read_bytes=0,write_bytes=0,video_read_bytes=0,video_write_bytes=0;
 longint npu_requested_read_bytes=0,npu_requested_write_bytes=0;
 always@(posedge clk)if(rst_n)begin
  if(nr_req_o&&nr_grant_i)npu_requested_read_bytes+=nr_beats_o*32;
  if(nw_req_o&&nw_grant_i)npu_requested_write_bytes+=nw_beats_o*32;
 end
 final $display("DDR_REALISM native_mhz=125 read_bytes=%0d write_bytes=%0d video_read_bytes=%0d video_write_bytes=%0d npu_requested_read_bytes=%0d npu_requested_write_bytes=%0d video_pixels=%0d video_underflows=%0d model_board_calibrated=0 vendor_ddr_controller=0",read_bytes,write_bytes,video_read_bytes,video_write_bytes,npu_requested_read_bytes,npu_requested_write_bytes,video_pixels,video_underflows);
'''
    # SV function result part-select needs a temporary variable for portability.
    video=video.replace('initial for(integer z=0;z<11059200;z++)video_mem[z]=video_word((z%3686400)/4)[(z%4)*8+:8];',
        'initial begin reg[31:0]vp;for(integer z=0;z<11059200;z++)begin vp=video_word((z%3686400)/4);video_mem[z]=vp[(z%4)*8+:8];end end')
    if int(SIM.name.rsplit('_R',1)[1])>=6:
        # A missing video write must not pass by reading a preloaded expected
        # frame. Native W0 writes are the only way to replace this poison.
        video=one(video,'initial begin reg[31:0]vp;for(integer z=0;z<11059200;z++)begin vp=video_word((z%3686400)/4);video_mem[z]=vp[(z%4)*8+:8];end end',
                  "initial for(integer z=0;z<11059200;z++)video_mem[z]=8'ha5;")
        video+='''
 final if(video_enable&&video_pixels>0)begin
  if(video_write_bytes<3686400||video_read_bytes<video_pixels*4)
    $fatal(1,"VIDEO_TRANSFER_COVERAGE write=%0d read=%0d pixels=%0d",video_write_bytes,video_read_bytes,video_pixels);
  $display("VIDEO_POISON_COVERAGE write=%0d read=%0d pixels=%0d expected_preloaded=0",video_write_bytes,video_read_bytes,video_pixels);
 end
'''
    s=one(s,' DMA4DDR_ctrl_v1 #(',video+' DMA4DDR_ctrl_v1 #(')
    # RR observer belongs to the service clock, RAM to the fixed native clock.
    a=s.index('   if(u_ddr.WR_S==0');b=s.index('   if(awvalid&&awready)',a)
    rr=s[a:b];s=s[:a]+s[b:]
    s=one(s,' always @(posedge clk)begin',' always @(posedge ddr_clk)begin')
    s=one(s,' // A byte-addressed independent AXI RAM.', ' always@(posedge clk)if(rst_n)begin\n'+rr+' end\n // A byte-addressed independent AXI RAM.')
    s=one(s,'waddr<=memory_index(awaddr);',"waddr<=(awaddr<30'h03000000)?video_index(awaddr):memory_index(awaddr);wvideo<=(awaddr<30'h03000000);bid<=awid;")
    s=one(s,'raddr<=memory_index(araddr);',"raddr<=(araddr<30'h03000000)?video_index(araddr):memory_index(araddr);rvideo<=(araddr<30'h03000000);rid<=arid;")
    s=one(s,'for(k=0;k<32;k=k+1)if(wstrb[k])mem[waddr+k]<=wdata[k*8+:8];',
      'for(k=0;k<32;k=k+1)if(wstrb[k])begin if(wvideo)video_mem[waddr+k]<=wdata[k*8+:8];else mem[waddr+k]<=wdata[k*8+:8];write_bytes++;if(wvideo)video_write_bytes++;end')
    s=one(s,'for(k=0;k<32;k=k+1)rdata[k*8+:8]<=mem[raddr+k];',
      'for(k=0;k<32;k=k+1)rdata[k*8+:8]<=rvideo?video_mem[raddr+k]:mem[raddr+k];')
    s=one(s,'if(rvalid&&rready)begin','if(rvalid&&rready)begin\n    read_bytes+=32;if(rvideo)video_read_bytes+=32;')
    # Keep the existing whole74 B/Fence check specific to NPU/CPU transactions;
    # continuously running video has independently checked outstanding traffic.
    s=one(s,'integer cycles=0,aw_count=0,ar_count=0,npu_aw_count=0,npu_ar_count=0,b_count=0;',
       'integer cycles=0,aw_count=0,ar_count=0,npu_aw_count=0,npu_ar_count=0,b_count=0;\n integer all_aw_count=0,all_b_count=0,all_ar_count=0;')
    s=one(s,'aw_count<=aw_count+1;', "all_aw_count<=all_aw_count+1;if(awaddr>=30'h03000000)aw_count<=aw_count+1;")
    s=one(s,'ar_count<=ar_count+1;', "all_ar_count<=all_ar_count+1;if(araddr>=30'h03000000)ar_count<=ar_count+1;")
    s=one(s,'b_count<=b_count+1;', 'all_b_count<=all_b_count+1;if(!wvideo)b_count<=b_count+1;')
    # This legacy model remains deliberately unchanged otherwise: it is not
    # calibrated, does not model banks/refresh/turnaround, and inserts R bubbles.
    return s

def prepare():
    p.deadline();assert not OUT.exists() and not SIM.exists()
    OUT.mkdir();SIM.mkdir();old=p.read(BASE/'INPUT_MANIFEST.json');rows=[]
    from run_cpu_plan_nominal74 import windows
    for row in old['inputs']:
        src=windows(row['path']);assert p.sha(src)==row['sha256']
        dst=SIM/row['role']/src.name;dst.parent.mkdir(exist_ok=True);assert not dst.exists()
        if src.name=='shared_dma_fixture.sv':dst.write_text(fixture(src.read_text()))
        elif src.name=='tb_graph74.sv':
            s=src.read_text();s=one(s,'reg ui_clk=0;always #4.000000 ui_clk=~ui_clk;',
              '''reg ui_clk=0;real service_half=4.0;integer service_mhz=125,enable_video=0;
 initial begin
  if($value$plusargs("APP_MHZ=%d",service_mhz))begin end
  if(service_mhz!=125&&service_mhz!=200)$fatal(1,"APP_MHZ must be125/200");
  service_half=500.0/service_mhz;
  if($value$plusargs("VIDEO=%d",enable_video))begin end
  $display("CLOCK_REALISM cpu_mhz=125 npu_mhz=100 app_mhz=%0d ddr_native_mhz=125 video=%0d",service_mhz,enable_video);
 end
 always #(service_half) ui_clk=~ui_clk;
 reg cpu_clk=0;always #4 cpu_clk=~cpu_clk;
 reg ddr_clk=0;always #4 ddr_clk=~ddr_clk;
 reg video_clk=0;always #6.734006734 video_clk=~video_clk;''')
            s=one(s,'.CPU_ASYNC_CLOCK(0)', '.CPU_ASYNC_CLOCK(1)')
            s=one(s,'.cpu_clk_i(ui_clk)', '.cpu_clk_i(cpu_clk)')
            s=one(s,'.UART_CLOCK_HZ(125_000_000), .SD_CLOCK_HZ(125_000_000)', '.UART_CLOCK_HZ(200_000_000), .SD_CLOCK_HZ(200_000_000)')
            s=one(s,'.clk(ui_clk),.rst_n,.inject_read_error', '.clk(ui_clk),.ddr_clk(ddr_clk),.video_clk(video_clk),.video_enable(enable_video!=0),.rst_n,.inject_read_error')
            # Upload is CPU work before any DDR/array activity. Count its real
            # successful MMIO writes as progress; retain the same1ms deadlock
            # threshold, protocol checks and complete numeric/cycle accounting.
            s=one(s,'if(last_aw!=ddr.aw_count||last_ar!=ddr.ar_count||last_products!=useful_products)begin',
                'if((enable_video!=0&&ddr.video_frames==0)||ep.h_wr_en||last_aw!=ddr.aw_count||last_ar!=ddr.ar_count||last_products!=useful_products)begin')
            s=one(s,'.rst_i(!rst_n),','.rst_i(!rst_n||(enable_video!=0&&ddr.video_frames==0)),')
            s=one(s,'always@(posedge ui_clk)if(rst_n&&cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg',
                'always@(posedge cpu_clk)if(rst_n&&cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg')
            dst.write_text(s)
        else:shutil.copyfile(src,dst)
        rows.append(dict(row,path=p.linux_path(dst),sha256=p.sha(dst),previous_sha256=row['sha256']))
    runner=(BASE/'runner.py').read_text()
    extra='''
replace_once("txt=execute([v/'sim',", "txt=execute([v/'sim','+APP_MHZ=125','+VIDEO=0',")
replace_once("rec['variant']=variant;", "rec['ddr_model']={'native_mhz':125,'data_width':256,'real_axi_cdc':True,'vendor_ddr_controller':False,'board_bandwidth_calibrated':False,'video_enabled':False,'legacy_stall_policy':True};rec['application_mhz']=125;rec['cpu_async_clock']=True;rec['variant']=variant;")
'''
    if int(SIM.name.rsplit('_R',1)[1])>=3:
        extra=extra.replace("'+APP_MHZ=125','+VIDEO=0'","'+APP_MHZ=200','+VIDEO=1'")
        extra=extra.replace("'video_enabled':False","'video_enabled':True").replace("rec['application_mhz']=125","rec['application_mhz']=200")
    runner=one(runner,'exec(compile(source, str(__file__), "exec"), globals())',extra+'\nexec(compile(source, str(__file__), "exec"), globals())')
    (SIM/'runner.py').write_text(runner)
    shutil.copyfile(__file__,SIM/'provenance/service_study.py')
    rows.append(dict(role='provenance',path=p.linux_path(SIM/'provenance/service_study.py'),sha256=p.sha(SIM/'provenance/service_study.py')))
    p.save(SIM/'INPUT_MANIFEST.json',dict(old,variant='resource_s42_ddr_service_realism_'+SIM.name.rsplit('_',1)[1].lower(),inputs=rows,runner_sha256=p.sha(SIM/'runner.py'),
      scope='Four clocks; real DMA and real256bit AXI CDC, legacy AXI RAM pinned125MHz. Optional720p60 realW0/R0, actual16MiB video buffer stride and strict W0->R0 frame commit; one-frame warmup before CPU boot. No vendor DDR/PHY or board calibration.',
      clock_MHz=dict(cpu=125,npu=100,ddr_native=125,application=[125,200]),promoted=False,full74=False))
    p.save(OUT/'CURRENT_SCOPE.json',dict(timestamp=p.now(),cpu_core_unchanged=True,npu_datapath_unchanged=True,
      historical_deadline=p.read(p.ROUND/'POLICY.json')['deadline_utc'],deadline_revoked_by_user=True,continuation_sha256=p.sha(p.ROUND/'USER_CONTINUATION_20261030_1248.json'),actual_board_bandwidth_known=False,selected_changed=False,
      tests=['app125 no video','app200 no video','app200720p60 video'],stage='prepared'))
    print(SIM,flush=True)

def full():
    p.deadline();m=p.read(SIM/'INPUT_MANIFEST.json');from run_cpu_plan_nominal74 import windows
    for row in m['inputs']:assert p.sha(windows(row['path']))==row['sha256']
    assert p.sha(SIM/'runner.py')==m['runner_sha256']
    p.save(p.ROUND/'LIVE.json',dict(timestamp=p.now(),stage='S42_fixed_native125_CDC_full74',current=str(SIM),active_eda=True,historical_performance_nonregression=False))
    try:
        with p.serial_lease(simulation=True):r=execute(['wsl.exe','-d',p.contract()['wsl_distribution'],'--','python3',p.linux_path(SIM/'runner.py'),'--input-manifest',p.linux_path(SIM/'INPUT_MANIFEST.json')],SIM,SIM/'launcher.log',timeout=3600)
        p.save(OUT/'FULL74_LAUNCH.json',r)
    finally:p.save(p.ROUND/'LIVE.json',dict(timestamp=p.now(),stage='S42_review',current=str(SIM),active_eda=False,historical_performance_nonregression=False))
    assert r['exit_code']==0,r

def rerun(app,video):
    p.deadline();matches=[f for f in(p.P125/'results').glob('*_graph74_resource_s42_ddr_service_realism_'+SIM.name.rsplit('_',1)[1].lower()+'/RESULT.json')]
    assert len(matches)==1;f=matches[0];rec=p.read(f)
    assert rec['CPU74_nominal_function_pass'];prev=next(x for x in rec['runs'] if x['stage']=='nominal')
    cmd=prev['command'];cmd=[x for x in cmd if not x.startswith(('+APP_MHZ=','+VIDEO='))]
    cmd[1:1]=[f'+APP_MHZ={app}',f'+VIDEO={video}']
    # Preserve existing result; additional single-instance run has its own file.
    name=f'app{app}_video{video}';log=OUT/(name+'.log');assert not log.exists()
    p.save(p.ROUND/'LIVE.json',dict(timestamp=p.now(),stage='S42_'+name,current=str(SIM),active_eda=True,historical_performance_nonregression=False))
    linux_cmd=['python3','-c','import os,subprocess,sys;os.sched_setaffinity(0,sorted(os.sched_getaffinity(0))[:4]);sys.exit(subprocess.run(sys.argv[1:],cwd=sys.argv[1].rsplit("/",1)[0]).returncode)',*cmd]
    try:
        with p.serial_lease(simulation=True):r=execute(['wsl.exe','-d',p.contract()['wsl_distribution'],'--',*linux_cmd],OUT,log,timeout=900)
        txt=log.read_text(errors='replace');passed=r['exit_code']==0 and 'PASS P125_CPU74' in txt
        metrics={}
        if passed:
            metrics={k:int(v) for k,v in re.findall(r'(\w+)=(\d+)',txt.split('PASS P125_CPU74')[1].split('\n')[0])}
            assert all(metrics[k]==v for k,v in dict(ops=74,conv=63,raw32=15097600,useful=4371456000,peak=1024,source_oracle_preloaded=0,detections=4,verified_bytes=17555200).items())
            assert metrics['DDR_aw']==metrics['DDR_b']
        p.save(OUT/(name+'.json'),dict(timestamp=p.now(),pass_function=passed,application_mhz=app,video_enabled=bool(video),metrics=metrics,launch=r,
          source_result=str(f),source_manifest_sha256=p.sha(SIM/'INPUT_MANIFEST.json'),board_calibrated=False,vendor_ddr_controller=False,promoted=False))
        assert passed,r
    finally:p.save(p.ROUND/'LIVE.json',dict(timestamp=p.now(),stage='S42_review',current=str(SIM),active_eda=False,historical_performance_nonregression=False))

if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('action',choices=['prepare','full','rerun']);a.add_argument('--app',type=int,default=200);a.add_argument('--video',type=int,default=0);a.add_argument('--revision',default='R1');args=a.parse_args()
    assert re.fullmatch('R[0-9]+',args.revision)
    OUT=OUT.with_name('S42_DDR_SERVICE_REALISM_'+args.revision)
    SIM=SIM.with_name('RESOURCE_S42_DDR_SERVICE_REALISM_'+args.revision)
    if args.action=='rerun':rerun(args.app,args.video)
    else:globals()[args.action]()
