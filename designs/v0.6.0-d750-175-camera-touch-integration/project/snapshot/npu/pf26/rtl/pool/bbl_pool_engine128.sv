`timescale 1ns/1ps
// Resident NHWC INT8 pooling Ball.
// One spatial point occupies one 128-bit row (up to 16 channels). Padding is
// excluded from AVG's divisor and from MAX samples. GLOBAL_AVG reuses the same
// engine by scanning the complete input plane and emits one output point.
module bbl_pool_engine128 #(
    parameter integer BANK_W=3,
    parameter integer ADDR_W=8
)(
    input wire clk,input wire rst_n,
    input wire cmd_valid_i,output wire cmd_ready_o,input wire[7:0]cmd_tag_i,
    input wire[BANK_W-1:0]cmd_src_bank_i,input wire[BANK_W-1:0]cmd_dst_bank_i,
    input wire[ADDR_W-1:0]cmd_src_base_i,input wire[ADDR_W-1:0]cmd_dst_base_i,
    input wire[7:0]cmd_in_h_i,input wire[7:0]cmd_in_w_i,input wire[4:0]cmd_channels_i,
    input wire[3:0]cmd_kernel_h_i,input wire[3:0]cmd_kernel_w_i,
    input wire[3:0]cmd_stride_h_i,input wire[3:0]cmd_stride_w_i,
    input wire[3:0]cmd_pad_top_i,input wire[3:0]cmd_pad_left_i,
    input wire[7:0]cmd_out_y_i,input wire[7:0]cmd_out_x_i,
    input wire[4:0]cmd_points_i,input wire[7:0]cmd_out_w_i,input wire[1:0]cmd_mode_i,
    output wire rd_valid_o,input wire rd_ready_i,output wire[BANK_W-1:0]rd_bank_o,
    output wire[ADDR_W-1:0]rd_row_o,input wire rd_rsp_valid_i,input wire[127:0]rd_rsp_data_i,
    output wire wr_valid_o,input wire wr_ready_i,output wire[BANK_W-1:0]wr_bank_o,
    output wire[ADDR_W-1:0]wr_row_o,output wire[127:0]wr_data_o,output wire[15:0]wr_strb_o,
    output wire done_valid_o,input wire done_ready_i,output wire[7:0]done_tag_o,
    output wire[1:0]done_status_o,output wire busy_o
);
    localparam[1:0]MODE_MAX=2'd0,MODE_AVG=2'd1,MODE_GLOBAL_AVG=2'd2;
    localparam[2:0]S_IDLE=0,S_SCAN=1,S_READ=2,S_WAIT=3,S_PACK=4,S_AVG_WAIT=5,S_WRITE=6,S_DONE=7;
    reg[2:0]state_r;reg[7:0]tag_r;reg[BANK_W-1:0]src_bank_r,dst_bank_r;
    reg[ADDR_W-1:0]src_base_r,dst_base_r;
    // S108: capture the completed pool read row at the local S_SCAN/S_READ
    // boundary.  The coordinate multiply/add cone now ends in a pool-local FF;
    // the shared scratchpad sees only a registered address.  S_SCAN already
    // occupied this cycle, so this adds no state and no request-throughput loss.
    reg[ADDR_W-1:0]rd_row_r;
    reg[7:0]in_h_r,in_w_r,out_y_r,out_x_r,out_w_r;
    reg[4:0]channels_r,points_r,point_r;reg[3:0]kernel_h_r,kernel_w_r,stride_h_r,stride_w_r,pad_top_r,pad_left_r;
    reg[1:0]mode_r;reg[7:0]ky_r,kx_r;reg[15:0]sample_count_r;reg protocol_error_r;
    reg signed[16:0]acc_r[0:15];reg[127:0]max_packed_r,avg_packed_r;reg[2:0]avg_wait_r;integer li;
    // S64: use the existing five AVG wait cycles as a real divider pipeline.
    // The former dynamic "/ sample_count" cone crossed ~98 CARRY4s even with
    // the audited six-cycle multicycle.  Saturating lanes are classified at
    // S_PACK; non-saturating magnitudes need only eight quotient bits, two of
    // which are retired per S_AVG_WAIT cycle without adding a state or cycle.
    reg[16:0]avg_div_rem_r[0:15];
    reg[7:0]avg_div_low_r[0:15],avg_div_quot_r[0:15];
    reg[15:0]avg_div_neg_r,avg_div_sat_r,avg_div_zero_r;

    wire[7:0]eff_kh_w=(mode_r==MODE_GLOBAL_AVG)?in_h_r:{4'b0,kernel_h_r};
    wire[7:0]eff_kw_w=(mode_r==MODE_GLOBAL_AVG)?in_w_r:{4'b0,kernel_w_r};
    wire signed[10:0]iy_w=(mode_r==MODE_GLOBAL_AVG)?$signed({3'b0,ky_r}):
        $signed({3'b0,out_y_r})*$signed({7'b0,stride_h_r})+$signed({3'b0,ky_r})-$signed({7'b0,pad_top_r});
    wire signed[10:0]ix_w=(mode_r==MODE_GLOBAL_AVG)?$signed({3'b0,kx_r}):
        $signed({3'b0,out_x_r})*$signed({7'b0,stride_w_r})+$signed({3'b0,kx_r})-$signed({7'b0,pad_left_r});
    wire sample_valid_w=(iy_w>=0)&&(iy_w<$signed({3'b0,in_h_r}))&&(ix_w>=0)&&(ix_w<$signed({3'b0,in_w_r}));
    wire kernel_last_w=(ky_r+1'b1==eff_kh_w)&&(kx_r+1'b1==eff_kw_w);
    wire cmd_fire_w=cmd_valid_i&&cmd_ready_o,rd_fire_w=rd_valid_o&&rd_ready_i;
    wire wr_fire_w=wr_valid_o&&wr_ready_i,done_fire_w=done_valid_o&&done_ready_i;

    function automatic[18:0] avg_div2_step;
        input[16:0]rem;input[1:0]bits;input[15:0]divisor;
        reg[16:0]d,r0,r1;reg[1:0]qbits;
        begin
            d={1'b0,divisor};qbits=2'b0;
            if(divisor==0)begin r1=0;qbits=0;end
            else begin
                r0=(rem<<1)|bits[1];
                if(r0>=d)begin r0=r0-d;qbits[1]=1'b1;end
                r1=(r0<<1)|bits[0];
                if(r1>=d)begin r1=r1-d;qbits[0]=1'b1;end
            end
            avg_div2_step={r1,qbits};
        end
    endfunction
    reg[16:0]avg_abs_sum_w[0:15];integer avg_comb_i;
    always@*begin
        for(avg_comb_i=0;avg_comb_i<16;avg_comb_i=avg_comb_i+1)
            avg_abs_sum_w[avg_comb_i]=acc_r[avg_comb_i][16]?
                (~acc_r[avg_comb_i]+1'b1):acc_r[avg_comb_i];
    end
    reg[1:0]avg_div_bits_w[0:15];integer avg_bits_i;
    always@*begin
        for(avg_bits_i=0;avg_bits_i<16;avg_bits_i=avg_bits_i+1)begin
            case(avg_wait_r)
                3'd4:avg_div_bits_w[avg_bits_i]=avg_div_low_r[avg_bits_i][7:6];
                3'd3:avg_div_bits_w[avg_bits_i]=avg_div_low_r[avg_bits_i][5:4];
                3'd2:avg_div_bits_w[avg_bits_i]=avg_div_low_r[avg_bits_i][3:2];
                default:avg_div_bits_w[avg_bits_i]=avg_div_low_r[avg_bits_i][1:0];
            endcase
        end
    end
    wire[18:0]avg_div_step_w[0:15];genvar avg_div_g;
    generate for(avg_div_g=0;avg_div_g<16;avg_div_g=avg_div_g+1)begin:gen_avg_div_step
        assign avg_div_step_w[avg_div_g]=avg_div2_step(
            avg_div_rem_r[avg_div_g],avg_div_bits_w[avg_div_g],sample_count_r);
    end endgenerate
    reg[127:0]max_packed_w,avg_div_packed_w;always@*begin max_packed_w=0;avg_div_packed_w=0;
        for(li=0;li<16;li=li+1)if(li<channels_r)begin
            max_packed_w[li*8+:8]=(sample_count_r==0)?8'b0:acc_r[li][7:0];
            if(avg_div_zero_r[li])avg_div_packed_w[li*8+:8]=8'b0;
            else if(avg_div_sat_r[li])avg_div_packed_w[li*8+:8]=
                avg_div_neg_r[li]?8'h80:8'h7f;
            else if(avg_div_neg_r[li])avg_div_packed_w[li*8+:8]=
                (~avg_div_quot_r[li])+1'b1;
            else avg_div_packed_w[li*8+:8]=avg_div_quot_r[li];
        end
    end

    wire[ADDR_W-1:0]rd_row_reference_w=src_base_r+(iy_w*in_w_r)+ix_w;
    assign cmd_ready_o=(state_r==S_IDLE);assign rd_valid_o=(state_r==S_READ);assign rd_bank_o=src_bank_r;
    assign rd_row_o=rd_row_r;assign wr_valid_o=(state_r==S_WRITE);
    assign wr_bank_o=dst_bank_r;assign wr_row_o=dst_base_r+point_r;
    assign wr_data_o=(mode_r==MODE_MAX)?max_packed_r:avg_packed_r;assign wr_strb_o=16'hffff;
    assign done_valid_o=(state_r==S_DONE);assign done_tag_o=tag_r;assign done_status_o=protocol_error_r?2'd2:2'd0;
    assign busy_o=(state_r!=S_IDLE);

    task automatic advance_kernel;begin
        if(kx_r+1'b1==eff_kw_w)begin kx_r<=0;ky_r<=ky_r+1'b1;end else kx_r<=kx_r+1'b1;
    end endtask
    task automatic init_acc;begin sample_count_r<=0;for(li=0;li<16;li=li+1)
        acc_r[li]<=(mode_r==MODE_MAX)?-17'sd128:17'sd0;end endtask

    always@(posedge clk or negedge rst_n)begin
        if(!rst_n)begin state_r<=S_IDLE;tag_r<=0;src_bank_r<=0;dst_bank_r<=0;src_base_r<=0;dst_base_r<=0;
            rd_row_r<=0;in_h_r<=0;in_w_r<=0;out_y_r<=0;out_x_r<=0;out_w_r<=0;
            channels_r<=0;points_r<=0;point_r<=0;
            kernel_h_r<=0;kernel_w_r<=0;stride_h_r<=0;stride_w_r<=0;pad_top_r<=0;pad_left_r<=0;
            mode_r<=0;ky_r<=0;kx_r<=0;sample_count_r<=0;protocol_error_r<=0;
            max_packed_r<=0;avg_packed_r<=0;avg_wait_r<=0;
            avg_div_neg_r<=0;avg_div_sat_r<=0;avg_div_zero_r<=0;
            for(li=0;li<16;li=li+1)begin acc_r[li]<=0;avg_div_rem_r[li]<=0;
                avg_div_low_r[li]<=0;avg_div_quot_r[li]<=0;end
        end else case(state_r)
            S_IDLE:if(cmd_fire_w)begin tag_r<=cmd_tag_i;src_bank_r<=cmd_src_bank_i;dst_bank_r<=cmd_dst_bank_i;
                src_base_r<=cmd_src_base_i;dst_base_r<=cmd_dst_base_i;in_h_r<=cmd_in_h_i;in_w_r<=cmd_in_w_i;
                channels_r<=cmd_channels_i;kernel_h_r<=cmd_kernel_h_i;kernel_w_r<=cmd_kernel_w_i;
                stride_h_r<=cmd_stride_h_i;stride_w_r<=cmd_stride_w_i;pad_top_r<=cmd_pad_top_i;pad_left_r<=cmd_pad_left_i;
                out_y_r<=cmd_out_y_i;out_x_r<=cmd_out_x_i;points_r<=cmd_points_i;out_w_r<=cmd_out_w_i;
                mode_r<=cmd_mode_i;point_r<=0;ky_r<=0;kx_r<=0;sample_count_r<=0;protocol_error_r<=0;
                for(li=0;li<16;li=li+1)acc_r[li]<=(cmd_mode_i==MODE_MAX)?-17'sd128:17'sd0;
                state_r<=S_SCAN;end
            S_SCAN:begin
                if(sample_valid_w)begin
                    rd_row_r<=rd_row_reference_w;
                    state_r<=S_READ;
                end else if(kernel_last_w)state_r<=S_PACK;
                else advance_kernel();
            end
            S_READ:if(rd_fire_w)state_r<=S_WAIT;
            S_WAIT:begin
                if(rd_rsp_valid_i)begin
                    sample_count_r<=sample_count_r+1'b1;
                    for(li=0;li<16;li=li+1)begin
                        if(mode_r==MODE_MAX)begin if($signed(rd_rsp_data_i[li*8+:8])>acc_r[li])
                            acc_r[li]<=$signed(rd_rsp_data_i[li*8+:8]);end
                        else acc_r[li]<=acc_r[li]+$signed(rd_rsp_data_i[li*8+:8]);
                    end
                    if(kernel_last_w)state_r<=S_PACK;else begin advance_kernel();state_r<=S_SCAN;end
                end
            end
            S_PACK:begin
                if(mode_r==MODE_MAX)begin max_packed_r<=max_packed_w;state_r<=S_WRITE;end
                else begin
                    avg_wait_r<=3'd4;
                    for(li=0;li<16;li=li+1)begin
                        avg_div_neg_r[li]<=acc_r[li][16];
                        avg_div_zero_r[li]<=(sample_count_r==0);
                        avg_div_sat_r[li]<=(sample_count_r!=0)&&
                            ({7'b0,avg_abs_sum_w[li]}>={1'b0,sample_count_r,7'b0});
                        avg_div_rem_r[li]<={8'b0,avg_abs_sum_w[li][16:8]};
                        avg_div_low_r[li]<=avg_abs_sum_w[li][7:0];
                        avg_div_quot_r[li]<=0;
                    end
                    state_r<=S_AVG_WAIT;
                end
            end
            S_AVG_WAIT:begin
                if(avg_wait_r==0)begin avg_packed_r<=avg_div_packed_w;state_r<=S_WRITE;end
                else begin
                    for(li=0;li<16;li=li+1)begin
                        avg_div_rem_r[li]<=avg_div_step_w[li][18:2];
                        avg_div_quot_r[li]<={avg_div_quot_r[li][5:0],avg_div_step_w[li][1:0]};
                    end
                    avg_wait_r<=avg_wait_r-1'b1;
                end
            end
            S_WRITE:if(wr_fire_w)begin
                if(point_r+1'b1==points_r)state_r<=S_DONE;
                else begin point_r<=point_r+1'b1;if(out_x_r+1'b1==out_w_r)begin out_x_r<=0;out_y_r<=out_y_r+1'b1;end
                    else out_x_r<=out_x_r+1'b1;ky_r<=0;kx_r<=0;sample_count_r<=0;
                    for(li=0;li<16;li=li+1)acc_r[li]<=(mode_r==MODE_MAX)?-17'sd128:17'sd0;state_r<=S_SCAN;end
            end
            S_DONE:if(done_fire_w)state_r<=S_IDLE;
            default:state_r<=S_IDLE;
        endcase
    end
`ifndef SYNTHESIS
    // The coordinates are held from S_SCAN through S_READ.  Prove that the
    // locally registered request address is cycle-equivalent to the former
    // combinational output on every valid read cycle.
    always @(posedge clk)
        if (rst_n && (state_r==S_READ) && (rd_row_r !== rd_row_reference_w))
            $fatal(1,"S108 pool read-row capture diverged");
`endif
endmodule
