"""Recreate the video merge from frozen parents (development recipe)."""
raise SystemExit("ARCHIVAL ONLY: initial migration recipe predates reviewed integration fixes; use the checked-in snapshot.")

from pathlib import Path
import re
import shutil

root = Path(__file__).resolve().parents[1]
repo = root.parents[1]
s = root / 'project/snapshot/source'
b = repo / 'designs/v0.2.0-r0-ethernet-camera-720p/project/source'
c = repo / 'designs/v0.4.0-c09-cache-regions-npu-optional/project/snapshot/source'

def replace(x, a, z):
    assert x.count(a) == 1, (a[:100], x.count(a))
    return x.replace(a, z)

for name in ['WFIFO_VIDEO.v', 'RFIFO_VIDEO.v', 'sfifo.v']:
    shutil.copyfile(b / 'ddr' / name, s / 'ddr' / name)
shutil.copyfile(b / 'pc_w0_admission.sv', s / 'pc_w0_admission.sv')
p = s / 'ddr/DMA4DDR_ctrl_v1.v'
x = (c / 'ddr/DMA4DDR_ctrl_v1.v').read_text(encoding='utf-8-sig')
y = (b / 'ddr/DMA4DDR_ctrl_v1.v').read_text(encoding='utf-8-sig')
x = replace(x, '    parameter integer ENABLE_W0 = 1,', '    parameter integer ENABLE_W0 = 1,\n    parameter integer W0_PACKET_MODE = 0,')
x = replace(x, '    parameter integer ENABLE_R0 = 1,', '    parameter integer ENABLE_R0 = 1,\n    parameter integer R0_FRAME_DESCRIPTOR_ENABLE = 0,')
x = replace(x, '    input  wire            sys_rst_n,', '''    input  wire            sys_rst_n,
    output wire O_diag_w0_done, O_diag_w0_flush, O_diag_w0_full,
    output wire [31:0] O_diag_w0_input, O_diag_w0_state,
    output wire [7:0] O_diag_w0_bufn,
    input wire I_W0_abort_toggle,
    output wire O_W0_abort_done_toggle,
    output wire [31:0] O_R0_frame_sequence,
    output wire O_R0_frame_sequence_valid,''')
for chan in ['w0', 'r0']:
    pat = r'if \(ENABLE_' + chan.upper() + r' != 0\) begin : g_' + chan + r'_enabled.*?endgenerate'
    new = re.search(pat, y, re.S).group()
    x, n = re.subn(pat, lambda m: new, x, flags=re.S)
    assert n == 1
x = replace(x, 'wire  [AXI_ADDR_WIDTH-1:0]      W1_addr;', 'assign O_diag_w0_done = O_w0_frame_done;\nassign O_diag_w0_bufn = O_w0_frame_bufn;\nwire  [AXI_ADDR_WIDTH-1:0]      W1_addr;')
x = x.replace(') u_W3FIFO_VIDEO (', ") u_W3FIFO_VIDEO (\n    .I_abort_toggle(1'b0), .O_abort_done_toggle(),")
p.write_text(x, encoding='utf-8')

p = s / 'b044_eth_w0_adapter.sv'
x = p.read_text(encoding='utf-8-sig')
x = replace(x, '    input  wire        w0_tready,', '    output wire        packet0_pending,')
x = replace(x, 'wire pc_packet0_pending, pc_ready_sticky;', 'wire pc_ready_sticky;')
x = x.replace('.pc_packet0_pending(pc_packet0_pending)', '.pc_packet0_pending(packet0_pending)')
x = replace(x, 'endmodule', '    assign fcs_bad_count = pc_fcs_bad_count;\n    assign fcs_malformed_count = pc_fcs_malformed_count;\nendmodule')
p.write_text(x, encoding='utf-8')

p = s / 'c09_b044_integrated_top.sv'
x = p.read_text(encoding='utf-8-sig')
x = x.replace('// Project top level: colorbar -> DDR3 -> HDMI.', '// Integrated C09 CPU/Cache/UART/SD and B044 UDP -> shared DDR3 -> HDMI.')
x = x.replace('B044 Ethernet video source -> W0, on the shared pixel clock.', 'B044 Ethernet video source -> W0, in the 125 MHz reference domain.')
x = x.replace("wire [31:0] b044_r0_sequence = 32'd0;", 'wire [31:0] b044_r0_sequence;').replace("wire        b044_r0_sequence_valid = 1'b0;", 'wire        b044_r0_sequence_valid;')
start = x.index('    reg init_done_s1, init_done_s2;')
end = x.index('    b044_eth_w0_adapter #(', start)
x = x[:start] + '''    wire video_rx_rst_n;
    rst_sync #(.STAGES(8)) u_video_rx_rst (
        .clk(ref_clk), .rst_n_in(ddr_ip_reset_n && pll_lock),
        .rst_n_out(video_rx_rst_n));
    (* ASYNC_REG = "TRUE" *) reg [1:0] init_done_ref;
    always @(posedge ref_clk or negedge video_rx_rst_n)
        if (!video_rx_rst_n) init_done_ref <= 0;
        else init_done_ref <= {init_done_ref[0], ddr_init_done};
    wire frame_slot_ready, frame_enable, packet0_pending;
    wire b044_frame_ready = init_done_ref[1] && frame_slot_ready;
    wire video_w0_tuser = w0_tuser && frame_enable;
    wire video_w0_tvalid = w0_tvalid && frame_enable;
    wire video_w0_tlast = w0_tlast && frame_enable;
''' + x[end:]
x = x.replace('.pix_rst_n(pix_reset_n), .rst_n(rst_in)', '.pix_rst_n(pix_reset_n), .rst_n(video_rx_rst_n)')
x = replace(x, '.w0_tlast(w0_tlast), .w0_tready(w0_tready),', '.w0_tlast(w0_tlast), .packet0_pending(packet0_pending),')
start = x.index('    // Frame buffer index (double buffering)')
start = x.rfind('    //----------', 0, start)
end = x.index('    // The DMA / frame-buffer controller', start)
end = x.rfind('    //----------', start, end)
x = x[:start] + '''    // Three video slots advance only on actual W0 AXI completion.
    // A partial-frame restart waits for FIFO drain/reset acknowledgement.
    localparam integer N_BUFS = 3;
    wire [2:0] wr_ring;
    wire w0_abort_toggle, w0_abort_done_toggle;
    wire diag_w0_done, diag_w0_full;
    wire [7:0] diag_w0_bufn;
    reg diag_w0_done_d, w0_commit_toggle_core;
    reg [7:0] rd_bufn;
    always @(posedge core_clk or negedge dma_ui_rst_n) begin
        if (!dma_ui_rst_n) begin
            diag_w0_done_d <= 0; w0_commit_toggle_core <= 0; rd_bufn <= 0;
        end else begin
            diag_w0_done_d <= diag_w0_done;
            if (diag_w0_done && !diag_w0_done_d) begin
                w0_commit_toggle_core <= ~w0_commit_toggle_core;
                rd_bufn <= diag_w0_bufn;
            end
        end
    end
    pc_w0_admission #(.PREPARSER_FENCE(1)) u_pc_w0_admission (
        .clk(ref_clk), .rst_n(video_rx_rst_n),
        .frame_start(b044_frame_start), .frame_bad(b044_frame_bad),
        .packet0_pending(packet0_pending), .can_start_frame(frame_slot_ready),
        .fifo_overflow(diag_w0_full), .pixel_valid(w0_tvalid), .pixel_last(w0_tlast),
        .commit_toggle(w0_commit_toggle_core), .abort_done_toggle(w0_abort_done_toggle),
        .frame_enable(frame_enable), .abort_toggle(w0_abort_toggle),
        .write_ring(wr_ring), .debug_word());
    (* ASYNC_REG = "TRUE" *) reg [2:0] wr_ring_s1, wr_ring_s2;
    reg [7:0] wr_bufn;
    always @(posedge core_clk or negedge dma_ui_rst_n) begin
        if (!dma_ui_rst_n) begin
            wr_ring_s1 <= 3'b001; wr_ring_s2 <= 3'b001; wr_bufn <= 0;
        end else begin
            wr_ring_s1 <= wr_ring; wr_ring_s2 <= wr_ring_s1;
            case (wr_ring_s2)
                3'b001: wr_bufn <= 0;
                3'b010: wr_bufn <= 1;
                3'b100: wr_bufn <= 2;
                default: wr_bufn <= wr_bufn;
            endcase
        end
    end
    // Cross the HDMI request as an event, preserving the one-cycle pulse.
    reg r0_req_toggle_pix;
    always @(posedge pix_clk or negedge pix_reset_n)
        if (!pix_reset_n) r0_req_toggle_pix <= 0;
        else if (r0_en) r0_req_toggle_pix <= ~r0_req_toggle_pix;
    (* ASYNC_REG = "TRUE" *) reg [1:0] r0_req_sync_core;
    reg r0_req_seen_core;
    always @(posedge core_clk or negedge dma_ui_rst_n) begin
        if (!dma_ui_rst_n) begin r0_req_sync_core <= 0; r0_req_seen_core <= 0; end
        else begin
            r0_req_sync_core <= {r0_req_sync_core[0], r0_req_toggle_pix};
            r0_req_seen_core <= r0_req_sync_core[1];
        end
    end
    wire r0_en_core = r0_req_sync_core[1] ^ r0_req_seen_core;

''' + x[end:]
x = replace(x, '.ENABLE_W0        (1),', '.ENABLE_W0        (1),\n        .W0_PACKET_MODE   (1),\n        .R0_FRAME_DESCRIPTOR_ENABLE(1),')
x = replace(x, '.I_W0_wclk        (pix_clk),', '''.I_W0_wclk        (ref_clk),
        .I_W0_abort_toggle(w0_abort_toggle),
        .O_W0_abort_done_toggle(w0_abort_done_toggle),
        .O_diag_w0_done(diag_w0_done), .O_diag_w0_full(diag_w0_full),
        .O_diag_w0_bufn(diag_w0_bufn),''')
x = x.replace('.I_W0_tuser       (w0_tuser)', '.I_W0_tuser       (video_w0_tuser)').replace('.I_W0_tvalid      (w0_tvalid)', '.I_W0_tvalid      (video_w0_tvalid)').replace('.I_W0_tlast       (w0_tlast)', '.I_W0_tlast       (video_w0_tlast)')
x = x.replace('.I_R0_en          (r0_en)', '.I_R0_en          (r0_en_core)')
x = replace(x, '.O_R0_tdata       (r0_tdata),', '.O_R0_tdata       (r0_tdata),\n        .O_R0_frame_sequence(b044_r0_sequence),\n        .O_R0_frame_sequence_valid(b044_r0_sequence_valid),')
x = x.replace('D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/boot_image.memh', 'boot_image.memh')
x = x.replace('// ---- W0 pixel stream (from the colourbar generator) -------------', '// ---- W0 packet stream from the 125 MHz Ethernet parser ----------').replace('// wclk is the PIXEL clock, not core_clk: the async FIFO inside the', '// wclk is ref_clk; the async FIFO inside the')
p.write_text(x, encoding='utf-8')
for name in ['c09_b044_integrated_top.sv', 'b044_eth_w0_adapter.sv']:
    shutil.copyfile(s / name, root / 'project/source' / name)

f = (b.parent / 'colorbar2hdmi_ddr_test.fdc').read_text(encoding='utf-8-sig')
f = f[f.index('create_clock -name {phy0_rxc}'):]
f = '\n'.join(l for l in f.splitlines() if 'set_clock_groups' not in l and 'define_attribute {i:u_pll.u_gpll}' not in l)
f = f.replace('u_ethernet_rx_video.', 'u_b044_eth.u_b044_link.').replace('u_ethernet_rx_video/', 'u_b044_eth/u_b044_link/')
(root / 'constraints/ethernet.fdc').write_text('# B044 PHY RX-ID assumptions and IO binding; needs candidate board validation.\n' + f + '\n', encoding='utf-8')
p = root / 'project/pds/add_candidate_sources.tcl'
x = p.read_text(encoding='utf-8-sig')
x = x.replace('set project_dir [file normalize [file join $candidate_dir project]]', 'set project_dir $candidate_dir')
x = x.replace('[file relative $source_root $full]', '[string range $full [expr {[string length $source_root]+1}] end]')
p.write_text(x, encoding='utf-8')
p = root / 'project/pds/run_candidate_pnr.tcl'
x = p.read_text(encoding='utf-8-sig')
x = replace(x, 'file mkdir $build_dir', 'file mkdir $build_dir\nfile copy -force [file join $project_dir snapshot source soc boot_image.memh] [file join $build_dir boot_image.memh]\ncd $build_dir')
x = replace(x, 'add_constraint [file join $project_dir .. constraints sd_placement.fdc]', 'add_constraint [file join $project_dir .. constraints sd_placement.fdc]\nadd_constraint [file join $project_dir .. constraints ethernet.fdc]')
p.write_text(x, encoding='utf-8')
print('Merged B044 video into C09 shared DMA and repaired PDS inputs.')
