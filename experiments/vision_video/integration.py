"""Build reviewed source deltas beside RC1, without touching its inputs."""
from pathlib import Path
import argparse
import difflib
import shutil
import sys

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'vision_closure'))
import run as c
import cpu
import release_candidate as rc

OUT=c.OUT.parent/'vision_video_r1'


def transport():
    rc.check_locked()
    folder=OUT/'transport_source'
    folder.mkdir(exist_ok=False)
    diffs=[]
    for name in ['WFIFO_VIDEO.v','DMA4DDR_ctrl_v1.v']:
        origin=rc.OUT/'source'/name
        text=old=rc.rtl_text(origin)
        if name=='WFIFO_VIDEO.v':
            text=cpu.replace(text,'input  I_fdma_wbusy,','input  I_fdma_wbusy,\ninput I_fdma_werror,')
            text=cpu.replace(text,'output reg             O_W0_frame_done,','output reg             O_W0_frame_done,\noutput reg O_W0_frame_error,')
            text=cpu.replace(text,"localparam    S_IDLE  = 2'd0;","reg frame_write_error;\nlocalparam    S_IDLE  = 2'd0;")
            text=cpu.replace(text,"              O_W0_frame_bufn    <= 8'd0;","              O_W0_frame_bufn    <= 8'd0;\n              O_W0_frame_error<=0;frame_write_error<=0;")
            text=cpu.replace(text,'        S_RST:begin','        S_RST:begin\n              frame_write_error<=0;O_W0_frame_error<=0;')
            text=cpu.replace(text,"          if (I_fdma_wbusy == 1'b0&&ddr_write_mode==WDDDR_mode) begin",
                "          if (I_fdma_wbusy == 1'b0&&ddr_write_mode==WDDDR_mode) begin\n"
                "            frame_write_error<=frame_write_error|I_fdma_werror;")
            text=cpu.replace(text,"              O_W0_frame_done    <= 1'b1;",
                "              O_W0_frame_done    <= 1'b1;\n              O_W0_frame_error<=frame_write_error|I_fdma_werror;")
        else:
            text=cpu.replace(text,'    output wire O_diag_w0_done, O_diag_w0_flush, O_diag_w0_full,',
                '    output wire O_diag_w0_done, O_diag_w0_flush, O_diag_w0_full,\n    output wire O_diag_w0_error,')
            text=cpu.replace(text,'wire           O_w0_frame_done;','wire           O_w0_frame_done;\nwire O_w0_frame_error;')
            text=cpu.replace(text,'    .O_W0_frame_done       (O_w0_frame_done),',
                '    .I_fdma_werror(I_fdma_werror),\n    .O_W0_frame_error(O_w0_frame_error),\n    .O_W0_frame_done       (O_w0_frame_done),')
            text=cpu.replace(text,"    assign O_w0_frame_done = 1'b0;","    assign O_w0_frame_done = 1'b0;\n    assign O_w0_frame_error=1'b0;")
            text=cpu.replace(text,'assign O_diag_w0_done = O_w0_frame_done;',
                'assign O_diag_w0_done = O_w0_frame_done;\nassign O_diag_w0_error=O_w0_frame_error;')
            text=cpu.replace(text,'    .O_W0_frame_done(O_w3_frame_done),',
                '    .I_fdma_werror(I_fdma_werror),\n    .O_W0_frame_error(),\n    .O_W0_frame_done(O_w3_frame_done),')
            text=cpu.replace(text,'    .I_R0_frame_done      (O_w0_frame_done),',
                '    .I_R0_frame_done      (O_w0_frame_done&&!O_w0_frame_error),')
        target=folder/name
        target.write_text(text,encoding='utf-8')
        diffs.extend(difflib.unified_diff(old.splitlines(True),text.splitlines(True),fromfile='rc1/'+name,tofile='video/'+name))
    (folder/'transport.patch').write_text(''.join(diffs))
    c.write(folder/'MANIFEST.json',{'status':'PREPARED_NOT_TESTED',
        'inputs':{str(p):c.sha(p) for p in folder.glob('*.v')},'rc1_locked':True})
    print('TRANSPORT_PREPARED',folder)


def system():
    rc.check_locked()
    folder=OUT/'rc2/source'
    folder.mkdir(parents=True,exist_ok=False)
    diffs=[]
    for name in ['vision_soc_endpoint.sv','colorbar2hdmi_ddr_test_125.sv','hdmi_readout.sv']:
        origin=rc.OUT/'source'/name
        text=old=rc.rtl_text(origin)
        if name=='vision_soc_endpoint.sv':
            text=cpu.replace(text,'module p125_graph74_cpu_endpoint(',
                'module p125_graph74_cpu_endpoint #(parameter VIDEO_INPUT=0)(\n'
                ' output wire video_request_o,video_release_o,\n'
                ' input wire video_frame_valid_i,video_fault_i,input wire[31:0]video_frame_base_i,video_frame_id_i,\n'
                ' output wire osd_cfg_wr_o,output wire[11:0]osd_cfg_addr_o,osd_cfg_rd_addr_o,\n'
                ' output wire[31:0]osd_cfg_data_o,input wire[31:0]osd_cfg_rd_data_i,')
            text=cpu.replace(text,"12'h000:n_rd_data=32'h50313703;","12'h000:n_rd_data=32'h50313704;")
            text=cpu.replace(text,"   default:n_rd_data=n_rd_addr[11:8]==6?post_cfg_data:0;",
                "   12'h0b0:n_rd_data={29'd0,video_fault_i,video_frame_valid_i,1'(VIDEO_INPUT!=0)};\n"
                "   12'h0b4:n_rd_data=source_frame_base;12'h0b8:n_rd_data=source_frame_id;\n"
                "   default:n_rd_data=n_rd_addr[11:8]==6?post_cfg_data:n_rd_addr[11:8]==7?osd_cfg_rd_data_i:0;")
            text=cpu.replace(text,' assign protocol_error=rearm_fault||',
                ' assign protocol_error=(VIDEO_INPUT!=0&&video_fault_i)||rearm_fault||')
            text=cpu.replace(text,"    default:if(n_wr_addr[11:8]!=6)control_error<=1;",
                "    default:if(n_wr_addr[11:8]!=6&&n_wr_addr[11:8]!=7)control_error<=1;")
            text=cpu.replace(text,' p125_unified_tagged_read_engine shared_reads(',
                ' p125_unified_tagged_read_engine #(.CAMERA_VIDEO(VIDEO_INPUT)) shared_reads(')
            first=text.index(' p125_camera_reader camera(')
            end=text.index(' p125_frozen_ingress ingress(',first)
            legacy=text[first:end]
            new=''' generate if(VIDEO_INPUT!=0)begin:video_camera
 vision_video32_reader camera(.clk(npu_clk),.rst_n(pre_run),
  .frame_valid(video_frame_valid_i),.frame_base(video_frame_base_i),.frame_id(video_frame_id_i),
  .tr_cmd(tr_cmd[1]),.tr_cmd_ready(tr_cmd_ready[1]),.tr_addr(tr_addr[1]),.tr_bytes(tr_bytes[1]),.tr_blocks(tr_blocks[1]),.tr_wide(tr_wide[1]),.tr_quad(tr_quad[1]),
  .tr_valid(tr_valid[1]),.tr_take(tr_take[1]),.tr_data(tr_data[1]),.tr_keep(tr_keep[1]),.tr_last(tr_last[1]),.tr_error(tr_error[1]),
  .m_valid(camera_valid),.m_ready(camera_ready),.m_pair(camera_pair),.m_last(camera_last),.protocol_error(camera_error),.done(camera_done),
  .source_bytes(),.source_pairs(),.accepted_frame_id());
 end else begin:legacy_camera
'''+legacy+''' end endgenerate
'''
            text=text[:first]+new+text[end:]
            text=cpu.replace(text,' wire pre_done,pre_error,k_ready,k_done,k_error;',
                ''' reg[31:0]source_frame_base,source_frame_id;
 assign video_request_o=VIDEO_INPUT!=0&&started&&lifecycle_n;
 assign video_release_o=VIDEO_INPUT!=0&&pre_done&&!protocol_error;
 assign osd_cfg_wr_o=n_wr_en&&n_wr_addr[11:8]==7;
 assign osd_cfg_addr_o=n_wr_addr;assign osd_cfg_data_o=n_wr_data;assign osd_cfg_rd_addr_o=n_rd_addr;
 always@(posedge npu_clk)begin
  if(!npu_rst_n||!lifecycle_n)begin source_frame_base<=0;source_frame_id<=0;end
  else if(started&&!pre_done&&video_frame_valid_i)begin source_frame_base<=video_frame_base_i;source_frame_id<=video_frame_id_i;end
 end
 wire pre_done,pre_error,k_ready,k_done,k_error;''')
        elif name=='hdmi_readout.sv':
            text=cpu.replace(text,'    output reg  [7:0]  b_out',
                '    output reg  [10:0] x_out,y_out,\n    output reg  [7:0]  b_out')
            text=cpu.replace(text,"            b_out   <= 8'd0;","            b_out   <= 8'd0;\n            x_out<=0;y_out<=0;")
            text=cpu.replace(text,'            de_out <= active_now;',
                '            de_out <= active_now;\n            x_out<=11\'(h_count-H_START);y_out<=11\'(v_count-V_START);')
        else:
            text=cpu.replace(text,'    wire core_clk, soc_clk_175, soc_pll_locked;',
                '''    wire video_request,video_release,video_frame_valid,video_fault,video_pause,video_quiet;
    wire[31:0]video_frame_base,video_frame_id;
    wire osd_cfg_wr;wire[11:0]osd_cfg_addr,osd_cfg_rd_addr;wire[31:0]osd_cfg_data,osd_cfg_rd_data;
    wire[10:0]video_pixel_x,video_pixel_y;
    wire raw_vs,raw_hs,raw_de;wire[7:0]raw_r,raw_g,raw_b;
    wire core_clk, soc_clk_175, soc_pll_locked;''')
            text=cpu.replace(text,'    p125_graph74_cpu_endpoint u_npu_endpoint(',
                '''    p125_graph74_cpu_endpoint #(.VIDEO_INPUT(1)) u_npu_endpoint(
      .video_request_o(video_request),.video_release_o(video_release),.video_frame_valid_i(video_frame_valid),
      .video_fault_i(video_fault),.video_frame_base_i(video_frame_base),.video_frame_id_i(video_frame_id),
      .osd_cfg_wr_o(osd_cfg_wr),.osd_cfg_addr_o(osd_cfg_addr),.osd_cfg_data_o(osd_cfg_data),
      .osd_cfg_rd_addr_o(osd_cfg_rd_addr),.osd_cfg_rd_data_i(osd_cfg_rd_data),''')
            text=cpu.replace(text,"        assign npu_clk_50 = 1'b0;",
                "        assign video_request=0;assign video_release=0;assign osd_cfg_wr=0;\n"
                "        assign osd_cfg_addr=0;assign osd_cfg_data=0;assign osd_cfg_rd_addr=0;\n"
                "        assign npu_clk_50 = 1'b0;")
            text=cpu.replace(text,'    pc_w0_admission #(.PREPARSER_FENCE(1)) u_pc_w0_admission (',
                '    pc_w0_admission #(.PREPARSER_FENCE(1),.ENABLE_PAUSE(1)) u_pc_w0_admission (\n'
                '        .pause_i(video_pause),.quiet_o(video_quiet),')
            text=cpu.replace(text,'    wire        diag_w0_done, diag_w0_flush, diag_w0_full;',
                '    wire        diag_w0_done, diag_w0_flush, diag_w0_full,diag_w0_error;')
            text=cpu.replace(text,'            rd_bufn_committed_core <= diag_w0_bufn;',
                '            if(!diag_w0_error)rd_bufn_committed_core <= diag_w0_bufn;')
            text=cpu.replace(text,'        .O_diag_w0_done   (diag_w0_done),',
                '        .O_diag_w0_done   (diag_w0_done),.O_diag_w0_error(diag_w0_error),')
            for port,value in [('vs_out','raw_vs'),('hs_out','raw_hs'),('de_out','raw_de'),
                ('r_out','raw_r'),('g_out','raw_g'),('b_out','raw_b')]:
                text=cpu.replace(text,f'        .{port}   ({port})' if len(port)==6 else f'        .{port}    ({port})',
                    f'        .{port}({value})')
            text=cpu.replace(text,'        .b_out(raw_b)\n',
                '        .b_out(raw_b),.x_out(video_pixel_x),.y_out(video_pixel_y)\n')
            marker='    // Status LEDs -- see the port comment for the mapping.'
            text=cpu.replace(text,marker,'''    // Video source is owned only until preprocessing and its DDR Fence retire.
    vision_video_lease u_video_lease(.uclk(core_clk),.urst_n(core_clk_rst_n),
      .nclk(npu_clk_50),.nrst_n(npu_rst_n),.pclk(video_wclk),.prst_n(rst_in),
      .frame_done(diag_w0_done),.frame_error(diag_w0_error),.frame_buf(diag_w0_bufn),
      .pause_parser(video_pause),.parser_quiet(video_quiet),.start(video_request),.release_frame(video_release),
      .frame_valid(video_frame_valid),.frame_base(video_frame_base),.frame_id(video_frame_id),.fault(video_fault),.busy());
    vision_detection_osd u_detection_osd(.nclk(npu_clk_50),.nrst_n(npu_rst_n),.pclk(pix_clk),.prst_n(pix_reset_n),
      .cfg_wr(osd_cfg_wr),.cfg_addr(osd_cfg_addr),.cfg_data(osd_cfg_data),.cfg_rd_addr(osd_cfg_rd_addr),.cfg_rd_data(osd_cfg_rd_data),
      .frame_boundary(r0_en),.pixel_x(video_pixel_x),.pixel_y(video_pixel_y),
      .de_i(raw_de),.hs_i(raw_hs),.vs_i(raw_vs),.rgb_i({raw_r,raw_g,raw_b}),
      .de_o(de_out),.hs_o(hs_out),.vs_o(vs_out),.rgb_o({r_out,g_out,b_out}),
      .displayed_frame_id(),.display_age(),.display_generation(),.protocol_error());

'''+marker)
        (folder/name).write_text(text,encoding='utf-8')
        diffs.extend(difflib.unified_diff(old.splitlines(True),text.splitlines(True),fromfile='rc1/'+name,tofile='rc2/'+name))
    sources={'p125_unified_tagged_read_engine.sv':OUT/'source/p125_unified_tagged_read_engine.sv',
        'pc_w0_admission.sv':OUT/'lease_verilator_r2/pc_w0_admission.sv'}
    for name in ['WFIFO_VIDEO.v','DMA4DDR_ctrl_v1.v']:
        sources[name]=OUT/'transport_source'/name
    for name in ['vision_video32_reader.sv','vision_video_lease.sv','vision_detection_osd.sv']:
        sources[name]=HERE/name
    for name,source in sources.items():shutil.copy2(source,folder/name)
    (folder/'integration.patch').write_text(''.join(diffs),encoding='utf-8')
    c.write(folder/'MANIFEST.json',{'status':'PREPARED_NOT_FULL_SOC_QUALIFIED',
        'inputs':{str(p):c.sha(p) for p in folder.iterdir() if p.suffix in ['.sv','.v']},'rc1_locked':True})
    print('RC2_SOURCE_PREPARED',folder)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('action',choices=['transport','system'],nargs='?',default='transport')
    args=parser.parse_args()
    if args.action=='transport':transport()
    else:system()
