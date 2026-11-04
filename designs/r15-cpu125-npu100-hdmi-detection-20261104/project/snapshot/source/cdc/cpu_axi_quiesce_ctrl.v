// SPDX-License-Identifier: BSD-3-Clause
// Two-domain loader halt/drain/reset barrier for I and D AXI CDC bridges.
// Gate raw AXI request VALID and READY with *_allow_s_o. Do not gate B/R.
// The CPU and caches keep clocking/responding until cpu_reset_s_o asserts.
// common_rst_i is a coordinated BOARD reset, not a loader HALT reset.
module cpu_axi_quiesce_ctrl #(
    parameter PORTS = 2,
    parameter COUNT_WIDTH = 8,
    parameter STOP_RESET_CYCLES = 3,
    parameter RELEASE_CYCLES = 3
) (
    input wire s_clk_i, input wire m_clk_i, input wire common_rst_i,
    input wire halt_request_m_i, input wire run_request_m_i,
    input wire uart_idle_m_i, input wire loader_idle_m_i,
    input wire [PORTS-1:0] cdc_active_s_i, input wire [PORTS-1:0] cdc_idle_s_i,
    input wire [PORTS-1:0] cdc_active_m_i, input wire [PORTS-1:0] cdc_idle_m_i,
    input wire [PORTS-1:0] raw_awvalid_s_i, input wire [PORTS-1:0] raw_wvalid_s_i,
    input wire [PORTS-1:0] raw_arvalid_s_i,
    input wire [PORTS-1:0] cdc_awready_s_i, input wire [PORTS-1:0] cdc_wready_s_i,
    input wire [PORTS-1:0] cdc_arready_s_i,
    input wire [PORTS*COUNT_WIDTH-1:0] aw_pending_s_i,
    input wire [PORTS*COUNT_WIDTH-1:0] wlast_pending_s_i,
    input wire [PORTS-1:0] wpartial_s_i,
    output wire [PORTS-1:0] aw_allow_s_o, output wire [PORTS-1:0] w_allow_s_o,
    output wire [PORTS-1:0] ar_allow_s_o,
    output reg cpu_reset_s_o,
    output wire halt_ack_m_o, output wire loader_owns_m_o,
    output wire source_drained_s_o, output wire source_stopped_s_o,
    output wire source_running_s_o,
    output reg protocol_error_s_o,
    output wire [2:0] source_state_o, output wire [2:0] fabric_state_o
);
    localparam S_START=0, S_RUN=1, S_DRAIN=2, S_DRAINED=3, S_STOPPED=4, S_RELEASE=5;
    localparam M_START=0, M_RUN=1, M_DRAIN=2, M_RESET_WAIT=3,
               M_OWNED=4, M_RUN_WAIT=5, M_RELEASE=6;
    (* PAP_ASYNC_REG = 1 *) reg [1:0] s_release_q, m_release_q;
    wire s_rst_n=s_release_q[1], m_rst_n=m_release_q[1];
    always @(posedge s_clk_i or posedge common_rst_i)
        if(common_rst_i) s_release_q<=0;
        else s_release_q<={s_release_q[0],1'b1};
    always @(posedge m_clk_i or posedge common_rst_i)
        if(common_rst_i) m_release_q<=0;
        else m_release_q<={m_release_q[0],1'b1};
    reg [2:0] s_state_q;
    (* syn_encoding="sequential" *) reg [2:0] m_state_q /* synthesis syn_useenables = 0 */;
    reg reset_level_m_q, run_level_m_q;
    (* syn_preserve=1,syn_useenables=0 *) reg halt_level_m_q;
    reg run_pending_m_q, halt_pending_m_q;
    reg [2:0] fabric_idle_count_q;
    reg [7:0] source_reset_count_q, release_count_q;
    reg [PORTS-1:0] aw_hold_q, w_hold_q, ar_hold_q;
    (* PAP_ASYNC_REG = 1 *) reg halt_meta_s_q, halt_sync_s_q;
    (* PAP_ASYNC_REG = 1 *) reg reset_meta_s_q, reset_sync_s_q;
    (* PAP_ASYNC_REG = 1 *) reg run_meta_s_q, run_sync_s_q;
    (* PAP_ASYNC_REG = 1 *) reg drained_meta_m_q, drained_sync_m_q;
    (* PAP_ASYNC_REG = 1 *) reg stopped_meta_m_q, stopped_sync_m_q;
    (* PAP_ASYNC_REG = 1 *) reg running_meta_m_q, running_sync_m_q;
    assign source_state_o=s_state_q;
    assign fabric_state_o=m_state_q;
    assign source_drained_s_o=(s_state_q==S_DRAINED || s_state_q==S_STOPPED);
    assign source_stopped_s_o=(s_state_q==S_STOPPED && source_reset_count_q>=STOP_RESET_CYCLES);
    assign source_running_s_o=(s_state_q==S_RUN && !cpu_reset_s_o);
    // Same transition edge as the FSM; no delayed ownership handoff.
    (* syn_preserve=1 *) reg loader_owns_q;
    assign loader_owns_m_o=loader_owns_q;
    always @(posedge m_clk_i or negedge m_rst_n) begin
        if(!m_rst_n) loader_owns_q<=0;
        else case(m_state_q)
            M_RESET_WAIT: loader_owns_q<=stopped_sync_m_q && (&cdc_idle_m_i);
            M_OWNED: loader_owns_q<=1;
            M_RUN_WAIT: loader_owns_q<=!(loader_idle_m_i && uart_idle_m_i &&
                                        (&cdc_idle_m_i) && stopped_sync_m_q);
            default: loader_owns_q<=0;
        endcase
    end
    assign halt_ack_m_o=(m_state_q==M_OWNED);

    genvar p;
    generate for(p=0;p<PORTS;p=p+1) begin : g_gate
        wire [COUNT_WIDTH-1:0] aw_count=aw_pending_s_i[p*COUNT_WIDTH+:COUNT_WIDTH];
        wire [COUNT_WIDTH-1:0] last_count=wlast_pending_s_i[p*COUNT_WIDTH+:COUNT_WIDTH];
        // Binary: AW < last+partial iff AW<last or AW==last && partial.
        // W's enclosing partial term already grants the in-progress burst.
        // Relational operators on the old extended sum return X whenever
        // any count/partial input contains X/Z. XOR with this physical-zero
        // term preserves that four-state behavior before the outer masks.
        wire unknown_count_w = ((^aw_count) ^ (^aw_count)) |
                               ((^last_count) ^ (^last_count)) |
                               (wpartial_s_i[p] ^ wpartial_s_i[p]);
        wire need_aw_w = ((aw_count < last_count) ||
                         ((aw_count == last_count) && wpartial_s_i[p])) ^ unknown_count_w;
        wire need_w_w = (last_count < aw_count) ^ unknown_count_w;
        // While draining, only existing offers or the missing half of an
        // already started write transaction may pass. AR gets no new offer.
        assign aw_allow_s_o[p]=(s_state_q==S_RUN) ||
            ((s_state_q==S_DRAIN) && (aw_hold_q[p] || need_aw_w));
        assign w_allow_s_o[p]=(s_state_q==S_RUN) ||
            ((s_state_q==S_DRAIN) && (w_hold_q[p] || wpartial_s_i[p] || need_w_w));
        assign ar_allow_s_o[p]=(s_state_q==S_RUN) ||
            ((s_state_q==S_DRAIN) && ar_hold_q[p]);
    end endgenerate

    // Source-register the cross-domain status to avoid combinational decode
    // glitches. State encodings are local; only individual levels cross domains.
    reg drained_level_s_q, stopped_level_s_q, running_level_s_q;
    always @(posedge s_clk_i or negedge s_rst_n) begin
        if(!s_rst_n) begin
            halt_meta_s_q<=0; halt_sync_s_q<=0;
            reset_meta_s_q<=0; reset_sync_s_q<=0;
            run_meta_s_q<=0; run_sync_s_q<=0;
        end else begin
            halt_meta_s_q<=halt_level_m_q; halt_sync_s_q<=halt_meta_s_q;
            reset_meta_s_q<=reset_level_m_q; reset_sync_s_q<=reset_meta_s_q;
            run_meta_s_q<=run_level_m_q; run_sync_s_q<=run_meta_s_q;
        end
    end
    always @(posedge m_clk_i or negedge m_rst_n) begin
        if(!m_rst_n) begin
            drained_meta_m_q<=0; drained_sync_m_q<=0;
            stopped_meta_m_q<=0; stopped_sync_m_q<=0;
            running_meta_m_q<=0; running_sync_m_q<=0;
        end else begin
            drained_meta_m_q<=drained_level_s_q; drained_sync_m_q<=drained_meta_m_q;
            stopped_meta_m_q<=stopped_level_s_q; stopped_sync_m_q<=stopped_meta_m_q;
            running_meta_m_q<=running_level_s_q; running_sync_m_q<=running_meta_m_q;
        end
    end
    always @(posedge s_clk_i or negedge s_rst_n) begin
        if(!s_rst_n) begin
            s_state_q<=S_START; cpu_reset_s_o<=1;
            source_reset_count_q<=0; release_count_q<=0;
            aw_hold_q<=0; w_hold_q<=0; ar_hold_q<=0;
            drained_level_s_q<=0; stopped_level_s_q<=0; running_level_s_q<=0;
            protocol_error_s_o<=0;
        end else begin
            drained_level_s_q<=source_drained_s_o;
            stopped_level_s_q<=source_stopped_s_o;
            running_level_s_q<=source_running_s_o;
            if(s_state_q==S_RUN || s_state_q==S_DRAIN) begin
                // Preserve any VALID already presented while READY was low.
                // Raw master payload remains stable because its READY is gated
                // by exactly the same allow bit used for the bridge VALID.
                aw_hold_q<=raw_awvalid_s_i & aw_allow_s_o & ~cdc_awready_s_i;
                w_hold_q<=raw_wvalid_s_i & w_allow_s_o & ~cdc_wready_s_i;
                ar_hold_q<=raw_arvalid_s_i & ar_allow_s_o & ~cdc_arready_s_i;
                if(|(aw_hold_q & ~raw_awvalid_s_i) || |(w_hold_q & ~raw_wvalid_s_i) ||
                   |(ar_hold_q & ~raw_arvalid_s_i)) protocol_error_s_o<=1;
            end else begin aw_hold_q<=0; w_hold_q<=0; ar_hold_q<=0; end
            case(s_state_q)
            S_START: begin
                cpu_reset_s_o<=1;
                if(run_sync_s_q && (&cdc_active_s_i) && !halt_sync_s_q && !reset_sync_s_q) begin
                    release_count_q<=0; s_state_q<=S_RELEASE;
                end
            end
            S_RUN: if(halt_sync_s_q) s_state_q<=S_DRAIN;
            S_DRAIN: begin
                // CPU/cache reset is forbidden until accepted requests and all
                // preserved offers have retired, even if forward FIFOs are empty.
                if((&cdc_idle_s_i) && !(|aw_hold_q) && !(|w_hold_q) && !(|ar_hold_q) &&
                   !(|(raw_awvalid_s_i & aw_allow_s_o)) &&
                   !(|(raw_wvalid_s_i & w_allow_s_o)) &&
                   !(|(raw_arvalid_s_i & ar_allow_s_o))) s_state_q<=S_DRAINED;
            end
            S_DRAINED: if(reset_sync_s_q) begin
                cpu_reset_s_o<=1; source_reset_count_q<=0; s_state_q<=S_STOPPED;
            end
            S_STOPPED: begin
                if(source_reset_count_q<STOP_RESET_CYCLES) source_reset_count_q<=source_reset_count_q+1'b1;
                if(run_sync_s_q && !halt_sync_s_q && !reset_sync_s_q && (&cdc_active_s_i)) begin
                    release_count_q<=0; s_state_q<=S_RELEASE;
                end
            end
            S_RELEASE: begin
                if(halt_sync_s_q || reset_sync_s_q || !run_sync_s_q || !(&cdc_active_s_i)) begin
                    release_count_q<=0; s_state_q<=S_START;
                end else if(release_count_q>=RELEASE_CYCLES-1) begin
                    cpu_reset_s_o<=0; s_state_q<=S_RUN;
                end else release_count_q<=release_count_q+1'b1;
            end
            default: begin s_state_q<=S_START; cpu_reset_s_o<=1; end
            endcase
        end
    end
    // Same edge/priority as the original three FSM assignment sites.
    wire halt_set=(m_state_q==M_RUN && halt_request_m_i) ||
        (m_state_q==M_RELEASE && running_sync_m_q && (halt_pending_m_q || halt_request_m_i));
    wire halt_clear=m_state_q==M_RUN_WAIT && loader_idle_m_i && uart_idle_m_i &&
        (&cdc_idle_m_i) && stopped_sync_m_q;
    always @(posedge m_clk_i or negedge m_rst_n) begin
        if(!m_rst_n) halt_level_m_q<=0;
        else if(halt_clear) halt_level_m_q<=0;
        else if(halt_set) halt_level_m_q<=1;
    end
    always @(posedge m_clk_i or negedge m_rst_n) begin
        if(!m_rst_n) begin
            m_state_q<=M_START;  reset_level_m_q<=0; run_level_m_q<=0;
            run_pending_m_q<=0; halt_pending_m_q<=0; fabric_idle_count_q<=0;
        end else begin
            // Pulses are converted into held requests; no pulse directly crosses.
            if(run_request_m_i && loader_owns_m_o) run_pending_m_q<=1;
            if(halt_request_m_i && (m_state_q==M_RELEASE || m_state_q==M_START)) halt_pending_m_q<=1;
            case(m_state_q)
            M_START: if(&cdc_active_m_i) begin run_level_m_q<=1; m_state_q<=M_RELEASE; end
            M_RELEASE: if(running_sync_m_q) begin
                if(halt_pending_m_q || halt_request_m_i) begin
                    halt_pending_m_q<=0;  run_level_m_q<=0;
                    fabric_idle_count_q<=0; m_state_q<=M_DRAIN;
                end else m_state_q<=M_RUN;
            end
            M_RUN: if(halt_request_m_i) begin
                 run_level_m_q<=0; fabric_idle_count_q<=0; m_state_q<=M_DRAIN;
            end
            M_DRAIN: begin
                if(drained_sync_m_q && (&cdc_idle_m_i) && (&cdc_active_m_i) && uart_idle_m_i) begin
                    if(fabric_idle_count_q>=2) begin reset_level_m_q<=1; m_state_q<=M_RESET_WAIT; end
                    else fabric_idle_count_q<=fabric_idle_count_q+1'b1;
                end else fabric_idle_count_q<=0;
            end
            M_RESET_WAIT: if(stopped_sync_m_q && (&cdc_idle_m_i)) m_state_q<=M_OWNED;
            M_OWNED: if(run_pending_m_q || run_request_m_i) m_state_q<=M_RUN_WAIT;
            M_RUN_WAIT: if(loader_idle_m_i && uart_idle_m_i && (&cdc_idle_m_i) && stopped_sync_m_q) begin
                // Return fabric ownership before requests/reset release cross to
                // source. Only the CPU/cache reset is released; CDC stays alive.
                run_pending_m_q<=0; reset_level_m_q<=0; 
                run_level_m_q<=1; m_state_q<=M_RELEASE;
            end
            default: begin m_state_q<=M_START; run_level_m_q<=0; end
            endcase
        end
    end
endmodule
