// CPU配置影子寄存器；只存原74层表实际使用的位，方形几何与地址对齐由ABI固定。
// 写配置不会改变运行中Job；submit锁定后，等待Job原有捕获边沿才允许下一组写入。
module p125_graph74_cpu_plan(
 input wire clk,rst_n,wr_en,input wire[11:0]wr_addr,input wire[31:0]wr_data,
 input wire submit,consume,input wire[6:0]submit_op,
 output wire[383:0]packed_plan_o,output wire complete,output reg locked,output reg protocol_error,
 output wire [2:0] kind,
 output wire [15:0] height,
 output wire [15:0] width,
 output wire [15:0] src_h,
 output wire [15:0] src_w,
 output wire [15:0] cin,
 output wire [15:0] cout,
 output wire [3:0] kernel,
 output wire [1:0] stride,
 output wire [4:0] shift,
 output wire [0:0] activation,
 output wire [31:0] dst,
 output wire [31:0] weight,
 output wire [31:0] bias,
 output wire [31:0] nbytes,
 output wire [31:0] src_a,
 output wire [31:0] src_b,
 output wire [2:0] segments,
 output wire [31:0] source_base_0,
 output wire [31:0] source_base_1,
 output wire [31:0] source_base_2,
 output wire [31:0] source_base_3,
 output wire [15:0] source_offset_0,
 output wire [15:0] source_offset_1,
 output wire [15:0] source_offset_2,
 output wire [15:0] source_offset_3,
 output wire [15:0] source_count_0,
 output wire [15:0] source_count_1,
 output wire [15:0] source_count_2,
 output wire [15:0] source_count_3,
 output wire [15:0] runtime_k,
 output wire [31:0] pixels,
 output wire [31:0] group_bytes,
 output wire [0:0] mesh80,
 output wire [3:0] ntlog,
 output wire [0:0] pf_eligible,
 output wire [6:0] pf_next_op,
 output wire [31:0] pf_next_weight,
 output wire [31:0] pf_next_bias,
 output wire [15:0] pf_next_cin,
 output wire [15:0] pf_next_k,
 output wire [8:0] pf_next_cout,
 output wire [3:0] pf_next_kernel,
 output wire [0:0] join_eligible,
 output wire [31:0] join_a,
 output wire [31:0] join_b,
 output wire [31:0] join_dst,
 output wire [31:0] join_bytes
);
 localparam integer BITS=384,WORDS=12;
 reg[BITS-1:0]plan_q;
 assign packed_plan_o=plan_q;
 reg[WORDS-1:0]written;
 assign complete=&written;
 wire in_window=wr_addr[11:8]==4'h1;
 wire word_address=(wr_addr[1:0]==0)&&wr_addr[7:2]<WORDS;
 always@(posedge clk)begin
  if(!rst_n)begin written<=0;locked<=0;protocol_error<=0;end
  else begin
   if(consume)locked<=0;
   if(submit)begin
    if(locked||!complete||submit_op<2||submit_op>=74)protocol_error<=1;
    locked<=!consume; // initialized bitmap persists until reset; unchanged words may be reused.
   end
   if(wr_en&&in_window)begin
    if(locked||!word_address)protocol_error<=1;
    else written[wr_addr[7:2]]<=1;
   end
  end
 end
 wire we_0=wr_en&&!locked&&(wr_addr==12'h100);
 always@(posedge clk)if(rst_n&&we_0)plan_q[0+:32]<=wr_data[31:0];
 wire we_1=wr_en&&!locked&&(wr_addr==12'h104);
 always@(posedge clk)if(rst_n&&we_1)plan_q[32+:32]<=wr_data[31:0];
 wire we_2=wr_en&&!locked&&(wr_addr==12'h108);
 always@(posedge clk)if(rst_n&&we_2)plan_q[64+:32]<=wr_data[31:0];
 wire we_3=wr_en&&!locked&&(wr_addr==12'h10c);
 always@(posedge clk)if(rst_n&&we_3)plan_q[96+:32]<=wr_data[31:0];
 wire we_4=wr_en&&!locked&&(wr_addr==12'h110);
 always@(posedge clk)if(rst_n&&we_4)plan_q[128+:32]<=wr_data[31:0];
 wire we_5=wr_en&&!locked&&(wr_addr==12'h114);
 always@(posedge clk)if(rst_n&&we_5)plan_q[160+:32]<=wr_data[31:0];
 wire we_6=wr_en&&!locked&&(wr_addr==12'h118);
 always@(posedge clk)if(rst_n&&we_6)plan_q[192+:32]<=wr_data[31:0];
 wire we_7=wr_en&&!locked&&(wr_addr==12'h11c);
 always@(posedge clk)if(rst_n&&we_7)plan_q[224+:32]<=wr_data[31:0];
 wire we_8=wr_en&&!locked&&(wr_addr==12'h120);
 always@(posedge clk)if(rst_n&&we_8)plan_q[256+:32]<=wr_data[31:0];
 wire we_9=wr_en&&!locked&&(wr_addr==12'h124);
 always@(posedge clk)if(rst_n&&we_9)plan_q[288+:32]<=wr_data[31:0];
 wire we_10=wr_en&&!locked&&(wr_addr==12'h128);
 always@(posedge clk)if(rst_n&&we_10)plan_q[320+:32]<=wr_data[31:0];
 wire we_11=wr_en&&!locked&&(wr_addr==12'h12c);
 always@(posedge clk)if(rst_n&&we_11)plan_q[352+:32]<=wr_data[31:0];
 assign kind={plan_q[25],plan_q[34],plan_q[24]};
 assign height={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[22],plan_q[16],plan_q[38],plan_q[12],plan_q[14],plan_q[49],1'b0,1'b0};
 assign width=height;
 assign src_h={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[46],plan_q[41],plan_q[37],plan_q[57],plan_q[39],plan_q[21],1'b0,1'b0};
 assign src_w=src_h;
 assign cin={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[56],plan_q[44],plan_q[74],plan_q[69],plan_q[30],plan_q[45],1'b0,1'b0,1'b0,1'b0};
 assign cout={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[40],plan_q[60],plan_q[80],plan_q[48],plan_q[64],1'b0,1'b0,1'b0,1'b0};
 assign kernel={1'b0,plan_q[66],plan_q[68],plan_q[65]};
 assign stride={plan_q[70],plan_q[63]};
 assign shift={1'b0,plan_q[95],plan_q[47],plan_q[73],plan_q[61]};
 assign activation={plan_q[96]};
 assign dst={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[89],plan_q[98],plan_q[82],plan_q[78],plan_q[111],plan_q[77],plan_q[75],plan_q[106],plan_q[86],plan_q[72],plan_q[105],plan_q[76],plan_q[71],plan_q[51],plan_q[100],plan_q[53],plan_q[84],plan_q[81],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign weight={1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[123],plan_q[79],plan_q[103],plan_q[88],plan_q[87],plan_q[119],plan_q[93],plan_q[90],plan_q[67],plan_q[83],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign bias={1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[112],plan_q[133],1'b0,plan_q[132],plan_q[101],1'b0,plan_q[110],1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[85],plan_q[102],plan_q[109],plan_q[127],plan_q[125],plan_q[94],plan_q[104],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign nbytes={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[144],plan_q[121],plan_q[113],plan_q[97],plan_q[116],plan_q[92],plan_q[91],plan_q[136],plan_q[107],plan_q[114],1'b0,plan_q[108],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign src_a={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[138],plan_q[117],plan_q[142],plan_q[130],plan_q[260],plan_q[139],plan_q[126],plan_q[137],plan_q[134],plan_q[128],plan_q[124],plan_q[122],plan_q[129],plan_q[148],plan_q[146],plan_q[145],plan_q[99],plan_q[115],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign src_b={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[226],plan_q[237],plan_q[295],plan_q[235],plan_q[131],plan_q[147],plan_q[228],plan_q[234],plan_q[225],plan_q[143],plan_q[233],plan_q[149],plan_q[224],plan_q[120],plan_q[118],plan_q[135],plan_q[141],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign segments={plan_q[182],plan_q[163],plan_q[177]};
 assign source_base_0={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[244],plan_q[243],plan_q[242],plan_q[261],plan_q[259],plan_q[264],plan_q[262],plan_q[158],plan_q[159],plan_q[155],plan_q[153],plan_q[156],plan_q[157],plan_q[151],plan_q[152],plan_q[154],plan_q[150],plan_q[140],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_base_1={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[173],plan_q[165],plan_q[171],plan_q[172],plan_q[189],plan_q[170],plan_q[184],plan_q[164],plan_q[162],plan_q[169],plan_q[229],plan_q[175],plan_q[160],plan_q[188],plan_q[166],plan_q[161],plan_q[168],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_base_2={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[183],plan_q[180],1'b0,plan_q[190],plan_q[178],plan_q[179],plan_q[186],plan_q[185],plan_q[200],plan_q[174],plan_q[236],plan_q[181],plan_q[187],plan_q[227],plan_q[176],plan_q[191],plan_q[167],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_base_3={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[50],plan_q[0],1'b0,plan_q[13],1'b0,1'b0,plan_q[241],plan_q[240],plan_q[239],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[230],plan_q[238],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_offset_0={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_offset_1={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_offset_2={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_offset_3={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_count_0={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_count_1={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_count_2={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign source_count_3={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign runtime_k={1'b0,1'b0,1'b0,1'b0,plan_q[256],plan_q[249],plan_q[248],plan_q[247],plan_q[246],plan_q[231],plan_q[232],plan_q[245],1'b0,1'b0,1'b0,1'b0};
 assign pixels={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[292],plan_q[293],plan_q[258],plan_q[257],plan_q[255],plan_q[254],plan_q[253],plan_q[252],plan_q[251],1'b0,plan_q[250],1'b0,1'b0,1'b0,1'b0};
 assign group_bytes={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign mesh80={plan_q[294]};
 assign ntlog={1'b0,1'b0,plan_q[265],plan_q[263]};
 assign pf_eligible={plan_q[266]};
 assign pf_next_op={plan_q[273],plan_q[272],plan_q[271],plan_q[270],plan_q[269],plan_q[268],plan_q[267]};
 assign pf_next_weight={1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[289],plan_q[288],plan_q[281],plan_q[280],plan_q[279],plan_q[278],plan_q[277],plan_q[276],plan_q[275],plan_q[274],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign pf_next_bias={1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[299],plan_q[298],1'b0,plan_q[297],plan_q[296],1'b0,plan_q[291],1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[290],plan_q[287],plan_q[286],plan_q[285],plan_q[284],plan_q[283],plan_q[282],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign pf_next_cin={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[304],plan_q[303],plan_q[302],plan_q[301],plan_q[300],1'b0,1'b0,1'b0,1'b0};
 assign pf_next_k={1'b0,1'b0,1'b0,1'b0,plan_q[312],plan_q[311],plan_q[310],plan_q[309],plan_q[308],plan_q[307],plan_q[306],plan_q[305],1'b0,1'b0,1'b0,1'b0};
 assign pf_next_cout={plan_q[317],plan_q[316],plan_q[315],plan_q[314],plan_q[313],1'b0,1'b0,1'b0,1'b0};
 assign pf_next_kernel={1'b0,1'b0,plan_q[319],plan_q[318]};
 assign join_eligible={plan_q[321]};
 assign join_a={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[338],plan_q[337],plan_q[336],plan_q[335],plan_q[334],plan_q[333],plan_q[332],plan_q[331],plan_q[330],plan_q[329],plan_q[328],plan_q[327],plan_q[326],plan_q[325],plan_q[324],plan_q[323],plan_q[322],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign join_b={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[355],plan_q[354],plan_q[353],plan_q[352],plan_q[351],plan_q[350],plan_q[349],plan_q[348],plan_q[347],plan_q[346],plan_q[345],plan_q[344],plan_q[343],plan_q[342],plan_q[341],plan_q[340],plan_q[339],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign join_dst={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[372],plan_q[371],plan_q[370],plan_q[369],plan_q[368],plan_q[367],plan_q[366],plan_q[365],plan_q[364],plan_q[363],plan_q[362],plan_q[361],plan_q[360],plan_q[359],plan_q[358],plan_q[357],plan_q[356],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
 assign join_bytes={1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,plan_q[380],plan_q[379],plan_q[378],plan_q[377],plan_q[376],plan_q[375],plan_q[374],plan_q[373],1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0,1'b0};
endmodule
