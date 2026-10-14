`timescale 1ns/1ps

module tb_integration_stream_fabric;
    localparam integer H = 8;
    localparam integer V = 4;
    localparam integer N = H*V;
    reg rx_clk=0, ddr_clk=0, cpu_clk=0, video_clk=0, rst_n=0;
    always #4  rx_clk = ~rx_clk;       // RGMII/GMII model
    always #5  ddr_clk = ~ddr_clk;     // shared DDR UI model
    always #3  cpu_clk = ~cpu_clk;     // 200 MHz CPU model
    always #7  video_clk = ~video_clk; // HDMI pixel/readout model

    reg [7:0] rx_data=0; reg rx_valid=0, rx_last=0, rx_error=0;
    reg cpu_wr_valid=0, cpu_rd_valid=0; reg [31:0] cpu_wr_addr=0, cpu_wr_data=0, cpu_rd_addr=0;
    wire cpu_wr_ready, cpu_rd_ready; wire [31:0] cpu_rd_data; wire cpu_rd_data_valid;
    reg uart_event=0, sd_dma_event=0;
    wire w0_tuser,w0_tvalid,w0_tlast; wire [31:0] w0_tdata;
    wire r0_tuser,r0_tvalid,r0_tlast,hdmi_valid; wire [31:0] r0_tdata; wire [15:0] hdmi_rgb565;
    wire [31:0] accepted_frames,dropped_frames,accepted_pixels,crc_error_count,w0_frame_count;
    wire [31:0] r0_frame_count,r0_pixel_count,cpu_ops,cpu_collision_count,uart_event_count,sd_dma_event_count;

    reg [15:0] expected [0:N-1];
    integer w0_seen=0, r0_seen=0, mismatch=0, i;

    integration_stream_fabric #(.H_ACTIVE(H),.V_ACTIVE(V)) dut (
        .rx_clk(rx_clk),.ddr_clk(ddr_clk),.cpu_clk(cpu_clk),.video_clk(video_clk),.rst_n(rst_n),
        .rx_data(rx_data),.rx_valid(rx_valid),.rx_last(rx_last),.rx_error(rx_error),
        .cpu_wr_valid(cpu_wr_valid),.cpu_wr_addr(cpu_wr_addr),.cpu_wr_data(cpu_wr_data),.cpu_wr_ready(cpu_wr_ready),
        .cpu_rd_valid(cpu_rd_valid),.cpu_rd_addr(cpu_rd_addr),.cpu_rd_ready(cpu_rd_ready),
        .cpu_rd_data(cpu_rd_data),.cpu_rd_data_valid(cpu_rd_data_valid),.uart_event(uart_event),.sd_dma_event(sd_dma_event),
        .w0_tuser(w0_tuser),.w0_tvalid(w0_tvalid),.w0_tdata(w0_tdata),.w0_tlast(w0_tlast),
        .r0_tuser(r0_tuser),.r0_tvalid(r0_tvalid),.r0_tdata(r0_tdata),.r0_tlast(r0_tlast),
        .hdmi_valid(hdmi_valid),.hdmi_rgb565(hdmi_rgb565),
        .accepted_frames(accepted_frames),.dropped_frames(dropped_frames),.accepted_pixels(accepted_pixels),
        .crc_error_count(crc_error_count),.w0_frame_count(w0_frame_count),.r0_frame_count(r0_frame_count),
        .r0_pixel_count(r0_pixel_count),.cpu_ops(cpu_ops),.cpu_collision_count(cpu_collision_count),
        .uart_event_count(uart_event_count),.sd_dma_event_count(sd_dma_event_count)
    );

    always @(posedge rx_clk) if (w0_tvalid) begin
        if (w0_seen >= N || w0_tdata[15:0] !== expected[w0_seen]) mismatch = mismatch + 1;
        if (w0_tuser !== (w0_seen==0)) mismatch = mismatch + 1;
        if (w0_tlast !== (w0_seen==N-1)) mismatch = mismatch + 1;
        w0_seen = w0_seen + 1;
    end
    always @(posedge video_clk) if (hdmi_valid) begin
        if (r0_seen >= N || hdmi_rgb565 !== expected[r0_seen]) mismatch = mismatch + 1;
        if (r0_tuser !== (r0_seen==0)) mismatch = mismatch + 1;
        if (r0_tlast !== (r0_seen==N-1)) mismatch = mismatch + 1;
        r0_seen = r0_seen + 1;
    end

    task automatic send_byte(input [7:0] b, input bit last, input bit bad);
        begin @(negedge rx_clk); rx_data=b; rx_valid=1; rx_last=last; rx_error=bad;
              @(negedge rx_clk); rx_valid=0; rx_last=0; rx_error=0; end
    endtask
    task automatic send_packet(input bit bad);
        integer k; reg [15:0] p;
        begin
            send_byte(8'h56,0,0); send_byte(8'h49,0,0); send_byte(8'h44,0,0); send_byte(8'h30,0,0);
            send_byte(8'h00,0,0); send_byte(8'h2A,0,0);
            send_byte(H[15:8],0,0); send_byte(H[7:0],0,0);
            send_byte(V[15:8],0,0); send_byte(V[7:0],0,0);
            for (k=0;k<N;k=k+1) begin
                p = 16'h1000 + k*16'h0031;
                expected[k] = p;
                send_byte(p[15:8],0,0);
                send_byte(p[7:0],k==N-1,bad && (k==N-1));
            end
        end
    endtask

    initial begin
        for(i=0;i<N;i=i+1) expected[i]=0;
        repeat(5) @(posedge rx_clk); rst_n=1;
        // Malformed frame proves error/drop accounting and recovery.
        send_byte(8'h00,0,0); send_byte(8'hAA,1,1);
        repeat(3) @(posedge rx_clk);
        fork
            begin send_packet(0); end
            begin
                repeat(12) @(posedge cpu_clk);
                cpu_wr_addr=32'h00000010; cpu_wr_data=32'hC09E0001; cpu_wr_valid=1;
                @(posedge cpu_clk); cpu_wr_valid=0;
                uart_event=1; sd_dma_event=1; @(posedge cpu_clk); uart_event=0; sd_dma_event=0;
                repeat(8) @(posedge cpu_clk);
                cpu_rd_addr=32'h00000010; cpu_rd_valid=1; @(posedge cpu_clk); cpu_rd_valid=0;
                // Attempting to touch the reserved video window must be rejected.
                cpu_wr_addr=32'h80000000; cpu_wr_data=32'hDEAD0001; cpu_wr_valid=1;
                @(posedge cpu_clk); cpu_wr_valid=0;
            end
        join
        // Allow the asynchronous R0 reader to drain the full frame before
        // evaluating the counters (32 pixels at this deliberately slow
        // simulation pixel clock needs more than 20 cycles after the fork).
        repeat(60) @(posedge video_clk);
        $display("INTEGRATION_METRICS accepted_frames=%0d dropped_frames=%0d accepted_pixels=%0d crc_errors=%0d w0=%0d r0=%0d cpu_ops=%0d collisions=%0d uart=%0d sd=%0d mismatches=%0d",
                 accepted_frames,dropped_frames,accepted_pixels,crc_error_count,w0_seen,r0_seen,
                 cpu_ops,cpu_collision_count,uart_event_count,sd_dma_event_count,mismatch);
        if (accepted_frames !== 1 || dropped_frames < 1 || accepted_pixels !== N ||
            w0_seen !== N || r0_seen !== N || mismatch !== 0 || cpu_collision_count !== 1 ||
            uart_event_count !== 1 || sd_dma_event_count !== 1) begin
            $display("FAIL: integration contract violation");
            $fatal(2);
        end
        $display("PASS: UDP/RGMII -> W0 -> DDR -> R0 -> HDMI RGB565 and concurrent CPU/SD/UART");
        // Keep the simulator alive for a fixed-duration batch run.  Some
        // ModelSim 2020.4 installations have a broken global FileWatch hook
        // on $finish/quit; the run script therefore stops by simulation time.
        #1000;
    end
endmodule
