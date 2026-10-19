// Generator : SpinalHDL dev    git head : 58837d37f92bea3a43dc7b0b6dee38038c85db6d
// Component : D2elAxiMerge
// Git hash  : 0dc189e1335d7ad0739c3298de09fcb3d2b956d4

`timescale 1ns/1ps

module D2elAxiMerge (
  input  wire          io_inputs_0_aw_valid,
  output wire          io_inputs_0_aw_ready,
  input  wire [31:0]   io_inputs_0_aw_payload_addr,
  input  wire [2:0]    io_inputs_0_aw_payload_id,
  input  wire [7:0]    io_inputs_0_aw_payload_len,
  input  wire [2:0]    io_inputs_0_aw_payload_size,
  input  wire [1:0]    io_inputs_0_aw_payload_burst,
  input  wire [3:0]    io_inputs_0_aw_payload_cache,
  input  wire [2:0]    io_inputs_0_aw_payload_prot,
  input  wire          io_inputs_0_w_valid,
  output wire          io_inputs_0_w_ready,
  input  wire [31:0]   io_inputs_0_w_payload_data,
  input  wire [3:0]    io_inputs_0_w_payload_strb,
  input  wire          io_inputs_0_w_payload_last,
  output wire          io_inputs_0_b_valid,
  input  wire          io_inputs_0_b_ready,
  output wire [2:0]    io_inputs_0_b_payload_id,
  output wire [1:0]    io_inputs_0_b_payload_resp,
  input  wire          io_inputs_0_ar_valid,
  output wire          io_inputs_0_ar_ready,
  input  wire [31:0]   io_inputs_0_ar_payload_addr,
  input  wire [2:0]    io_inputs_0_ar_payload_id,
  input  wire [7:0]    io_inputs_0_ar_payload_len,
  input  wire [2:0]    io_inputs_0_ar_payload_size,
  input  wire [1:0]    io_inputs_0_ar_payload_burst,
  input  wire [3:0]    io_inputs_0_ar_payload_cache,
  input  wire [2:0]    io_inputs_0_ar_payload_prot,
  output wire          io_inputs_0_r_valid,
  input  wire          io_inputs_0_r_ready,
  output wire [31:0]   io_inputs_0_r_payload_data,
  output wire [2:0]    io_inputs_0_r_payload_id,
  output wire [1:0]    io_inputs_0_r_payload_resp,
  output wire          io_inputs_0_r_payload_last,
  input  wire          io_inputs_1_aw_valid,
  output wire          io_inputs_1_aw_ready,
  input  wire [31:0]   io_inputs_1_aw_payload_addr,
  input  wire [2:0]    io_inputs_1_aw_payload_id,
  input  wire [7:0]    io_inputs_1_aw_payload_len,
  input  wire [2:0]    io_inputs_1_aw_payload_size,
  input  wire [1:0]    io_inputs_1_aw_payload_burst,
  input  wire [3:0]    io_inputs_1_aw_payload_cache,
  input  wire [2:0]    io_inputs_1_aw_payload_prot,
  input  wire          io_inputs_1_w_valid,
  output wire          io_inputs_1_w_ready,
  input  wire [31:0]   io_inputs_1_w_payload_data,
  input  wire [3:0]    io_inputs_1_w_payload_strb,
  input  wire          io_inputs_1_w_payload_last,
  output wire          io_inputs_1_b_valid,
  input  wire          io_inputs_1_b_ready,
  output wire [2:0]    io_inputs_1_b_payload_id,
  output wire [1:0]    io_inputs_1_b_payload_resp,
  input  wire          io_inputs_1_ar_valid,
  output wire          io_inputs_1_ar_ready,
  input  wire [31:0]   io_inputs_1_ar_payload_addr,
  input  wire [2:0]    io_inputs_1_ar_payload_id,
  input  wire [7:0]    io_inputs_1_ar_payload_len,
  input  wire [2:0]    io_inputs_1_ar_payload_size,
  input  wire [1:0]    io_inputs_1_ar_payload_burst,
  input  wire [3:0]    io_inputs_1_ar_payload_cache,
  input  wire [2:0]    io_inputs_1_ar_payload_prot,
  output wire          io_inputs_1_r_valid,
  input  wire          io_inputs_1_r_ready,
  output wire [31:0]   io_inputs_1_r_payload_data,
  output wire [2:0]    io_inputs_1_r_payload_id,
  output wire [1:0]    io_inputs_1_r_payload_resp,
  output wire          io_inputs_1_r_payload_last,
  output wire          io_output_aw_valid,
  input  wire          io_output_aw_ready,
  output wire [31:0]   io_output_aw_payload_addr,
  output wire [3:0]    io_output_aw_payload_id,
  output wire [7:0]    io_output_aw_payload_len,
  output wire [2:0]    io_output_aw_payload_size,
  output wire [1:0]    io_output_aw_payload_burst,
  output wire [3:0]    io_output_aw_payload_cache,
  output wire [2:0]    io_output_aw_payload_prot,
  output wire          io_output_w_valid,
  input  wire          io_output_w_ready,
  output wire [31:0]   io_output_w_payload_data,
  output wire [3:0]    io_output_w_payload_strb,
  output wire          io_output_w_payload_last,
  input  wire          io_output_b_valid,
  output wire          io_output_b_ready,
  input  wire [3:0]    io_output_b_payload_id,
  input  wire [1:0]    io_output_b_payload_resp,
  output wire          io_output_ar_valid,
  input  wire          io_output_ar_ready,
  output wire [31:0]   io_output_ar_payload_addr,
  output wire [3:0]    io_output_ar_payload_id,
  output wire [7:0]    io_output_ar_payload_len,
  output wire [2:0]    io_output_ar_payload_size,
  output wire [1:0]    io_output_ar_payload_burst,
  output wire [3:0]    io_output_ar_payload_cache,
  output wire [2:0]    io_output_ar_payload_prot,
  input  wire          io_output_r_valid,
  output wire          io_output_r_ready,
  input  wire [31:0]   io_output_r_payload_data,
  input  wire [3:0]    io_output_r_payload_id,
  input  wire [1:0]    io_output_r_payload_resp,
  input  wire          io_output_r_payload_last,
  input  wire          clk,
  input  wire          reset
);

  wire                reads_io_inputs_0_ar_ready;
  wire                reads_io_inputs_0_r_valid;
  wire       [31:0]   reads_io_inputs_0_r_payload_data;
  wire       [2:0]    reads_io_inputs_0_r_payload_id;
  wire       [1:0]    reads_io_inputs_0_r_payload_resp;
  wire                reads_io_inputs_0_r_payload_last;
  wire                reads_io_inputs_1_ar_ready;
  wire                reads_io_inputs_1_r_valid;
  wire       [31:0]   reads_io_inputs_1_r_payload_data;
  wire       [2:0]    reads_io_inputs_1_r_payload_id;
  wire       [1:0]    reads_io_inputs_1_r_payload_resp;
  wire                reads_io_inputs_1_r_payload_last;
  wire                reads_io_output_ar_valid;
  wire       [31:0]   reads_io_output_ar_payload_addr;
  wire       [3:0]    reads_io_output_ar_payload_id;
  wire       [7:0]    reads_io_output_ar_payload_len;
  wire       [2:0]    reads_io_output_ar_payload_size;
  wire       [1:0]    reads_io_output_ar_payload_burst;
  wire       [3:0]    reads_io_output_ar_payload_cache;
  wire       [2:0]    reads_io_output_ar_payload_prot;
  wire                reads_io_output_r_ready;
  wire                writes_io_inputs_0_aw_ready;
  wire                writes_io_inputs_0_w_ready;
  wire                writes_io_inputs_0_b_valid;
  wire       [2:0]    writes_io_inputs_0_b_payload_id;
  wire       [1:0]    writes_io_inputs_0_b_payload_resp;
  wire                writes_io_inputs_1_aw_ready;
  wire                writes_io_inputs_1_w_ready;
  wire                writes_io_inputs_1_b_valid;
  wire       [2:0]    writes_io_inputs_1_b_payload_id;
  wire       [1:0]    writes_io_inputs_1_b_payload_resp;
  wire                writes_io_output_aw_valid;
  wire       [31:0]   writes_io_output_aw_payload_addr;
  wire       [3:0]    writes_io_output_aw_payload_id;
  wire       [7:0]    writes_io_output_aw_payload_len;
  wire       [2:0]    writes_io_output_aw_payload_size;
  wire       [1:0]    writes_io_output_aw_payload_burst;
  wire       [3:0]    writes_io_output_aw_payload_cache;
  wire       [2:0]    writes_io_output_aw_payload_prot;
  wire                writes_io_output_w_valid;
  wire       [31:0]   writes_io_output_w_payload_data;
  wire       [3:0]    writes_io_output_w_payload_strb;
  wire                writes_io_output_w_payload_last;
  wire                writes_io_output_b_ready;
  wire                raw_aw_valid;
  wire                raw_aw_ready;
  wire       [31:0]   raw_aw_payload_addr;
  wire       [3:0]    raw_aw_payload_id;
  wire       [7:0]    raw_aw_payload_len;
  wire       [2:0]    raw_aw_payload_size;
  wire       [1:0]    raw_aw_payload_burst;
  wire       [3:0]    raw_aw_payload_cache;
  wire       [2:0]    raw_aw_payload_prot;
  wire                raw_w_valid;
  wire                raw_w_ready;
  wire       [31:0]   raw_w_payload_data;
  wire       [3:0]    raw_w_payload_strb;
  wire                raw_w_payload_last;
  wire                raw_b_valid;
  wire                raw_b_ready;
  wire       [3:0]    raw_b_payload_id;
  wire       [1:0]    raw_b_payload_resp;
  wire                raw_ar_valid;
  wire                raw_ar_ready;
  wire       [31:0]   raw_ar_payload_addr;
  wire       [3:0]    raw_ar_payload_id;
  wire       [7:0]    raw_ar_payload_len;
  wire       [2:0]    raw_ar_payload_size;
  wire       [1:0]    raw_ar_payload_burst;
  wire       [3:0]    raw_ar_payload_cache;
  wire       [2:0]    raw_ar_payload_prot;
  wire                raw_r_valid;
  wire                raw_r_ready;
  wire       [31:0]   raw_r_payload_data;
  wire       [3:0]    raw_r_payload_id;
  wire       [1:0]    raw_r_payload_resp;
  wire                raw_r_payload_last;
  wire                _zz_raw_b_valid;
  wire                _zz_io_output_b_ready;
  wire       [3:0]    _zz_raw_b_payload_id;
  wire       [1:0]    _zz_raw_b_payload_resp;
  wire                _zz_raw_r_valid;
  wire                _zz_io_output_r_ready;
  wire       [31:0]   _zz_raw_r_payload_data;
  wire       [3:0]    _zz_raw_r_payload_id;
  wire       [1:0]    _zz_raw_r_payload_resp;
  wire                _zz_raw_r_payload_last;
  wire                raw_aw_s2mPipe_valid;
  reg                 raw_aw_s2mPipe_ready;
  wire       [31:0]   raw_aw_s2mPipe_payload_addr;
  wire       [3:0]    raw_aw_s2mPipe_payload_id;
  wire       [7:0]    raw_aw_s2mPipe_payload_len;
  wire       [2:0]    raw_aw_s2mPipe_payload_size;
  wire       [1:0]    raw_aw_s2mPipe_payload_burst;
  wire       [3:0]    raw_aw_s2mPipe_payload_cache;
  wire       [2:0]    raw_aw_s2mPipe_payload_prot;
  reg                 raw_aw_rValidN;
  reg        [31:0]   raw_aw_rData_addr;
  reg        [3:0]    raw_aw_rData_id;
  reg        [7:0]    raw_aw_rData_len;
  reg        [2:0]    raw_aw_rData_size;
  reg        [1:0]    raw_aw_rData_burst;
  reg        [3:0]    raw_aw_rData_cache;
  reg        [2:0]    raw_aw_rData_prot;
  wire                raw_aw_s2mPipe_m2sPipe_valid;
  wire                raw_aw_s2mPipe_m2sPipe_ready;
  wire       [31:0]   raw_aw_s2mPipe_m2sPipe_payload_addr;
  wire       [3:0]    raw_aw_s2mPipe_m2sPipe_payload_id;
  wire       [7:0]    raw_aw_s2mPipe_m2sPipe_payload_len;
  wire       [2:0]    raw_aw_s2mPipe_m2sPipe_payload_size;
  wire       [1:0]    raw_aw_s2mPipe_m2sPipe_payload_burst;
  wire       [3:0]    raw_aw_s2mPipe_m2sPipe_payload_cache;
  wire       [2:0]    raw_aw_s2mPipe_m2sPipe_payload_prot;
  reg                 raw_aw_s2mPipe_rValid;
  reg        [31:0]   raw_aw_s2mPipe_rData_addr;
  reg        [3:0]    raw_aw_s2mPipe_rData_id;
  reg        [7:0]    raw_aw_s2mPipe_rData_len;
  reg        [2:0]    raw_aw_s2mPipe_rData_size;
  reg        [1:0]    raw_aw_s2mPipe_rData_burst;
  reg        [3:0]    raw_aw_s2mPipe_rData_cache;
  reg        [2:0]    raw_aw_s2mPipe_rData_prot;
  wire                when_Stream_l477;
  wire                raw_w_s2mPipe_valid;
  reg                 raw_w_s2mPipe_ready;
  wire       [31:0]   raw_w_s2mPipe_payload_data;
  wire       [3:0]    raw_w_s2mPipe_payload_strb;
  wire                raw_w_s2mPipe_payload_last;
  reg                 raw_w_rValidN;
  reg        [31:0]   raw_w_rData_data;
  reg        [3:0]    raw_w_rData_strb;
  reg                 raw_w_rData_last;
  wire                raw_w_s2mPipe_m2sPipe_valid;
  wire                raw_w_s2mPipe_m2sPipe_ready;
  wire       [31:0]   raw_w_s2mPipe_m2sPipe_payload_data;
  wire       [3:0]    raw_w_s2mPipe_m2sPipe_payload_strb;
  wire                raw_w_s2mPipe_m2sPipe_payload_last;
  reg                 raw_w_s2mPipe_rValid;
  reg        [31:0]   raw_w_s2mPipe_rData_data;
  reg        [3:0]    raw_w_s2mPipe_rData_strb;
  reg                 raw_w_s2mPipe_rData_last;
  wire                when_Stream_l477_1;
  reg                 _zz_1;
  reg                 _zz_io_output_b_ready_1;
  reg        [3:0]    _zz_raw_b_payload_id_1;
  reg        [1:0]    _zz_raw_b_payload_resp_1;
  wire                _zz_raw_b_valid_1;
  reg                 _zz_raw_b_valid_2;
  reg        [3:0]    _zz_raw_b_payload_id_2;
  reg        [1:0]    _zz_raw_b_payload_resp_2;
  wire                when_Stream_l477_2;
  wire                raw_ar_s2mPipe_valid;
  reg                 raw_ar_s2mPipe_ready;
  wire       [31:0]   raw_ar_s2mPipe_payload_addr;
  wire       [3:0]    raw_ar_s2mPipe_payload_id;
  wire       [7:0]    raw_ar_s2mPipe_payload_len;
  wire       [2:0]    raw_ar_s2mPipe_payload_size;
  wire       [1:0]    raw_ar_s2mPipe_payload_burst;
  wire       [3:0]    raw_ar_s2mPipe_payload_cache;
  wire       [2:0]    raw_ar_s2mPipe_payload_prot;
  reg                 raw_ar_rValidN;
  reg        [31:0]   raw_ar_rData_addr;
  reg        [3:0]    raw_ar_rData_id;
  reg        [7:0]    raw_ar_rData_len;
  reg        [2:0]    raw_ar_rData_size;
  reg        [1:0]    raw_ar_rData_burst;
  reg        [3:0]    raw_ar_rData_cache;
  reg        [2:0]    raw_ar_rData_prot;
  wire                raw_ar_s2mPipe_m2sPipe_valid;
  wire                raw_ar_s2mPipe_m2sPipe_ready;
  wire       [31:0]   raw_ar_s2mPipe_m2sPipe_payload_addr;
  wire       [3:0]    raw_ar_s2mPipe_m2sPipe_payload_id;
  wire       [7:0]    raw_ar_s2mPipe_m2sPipe_payload_len;
  wire       [2:0]    raw_ar_s2mPipe_m2sPipe_payload_size;
  wire       [1:0]    raw_ar_s2mPipe_m2sPipe_payload_burst;
  wire       [3:0]    raw_ar_s2mPipe_m2sPipe_payload_cache;
  wire       [2:0]    raw_ar_s2mPipe_m2sPipe_payload_prot;
  reg                 raw_ar_s2mPipe_rValid;
  reg        [31:0]   raw_ar_s2mPipe_rData_addr;
  reg        [3:0]    raw_ar_s2mPipe_rData_id;
  reg        [7:0]    raw_ar_s2mPipe_rData_len;
  reg        [2:0]    raw_ar_s2mPipe_rData_size;
  reg        [1:0]    raw_ar_s2mPipe_rData_burst;
  reg        [3:0]    raw_ar_s2mPipe_rData_cache;
  reg        [2:0]    raw_ar_s2mPipe_rData_prot;
  wire                when_Stream_l477_3;
  reg                 _zz_2;
  reg                 _zz_io_output_r_ready_1;
  reg        [31:0]   _zz_raw_r_payload_data_1;
  reg        [3:0]    _zz_raw_r_payload_id_1;
  reg        [1:0]    _zz_raw_r_payload_resp_1;
  reg                 _zz_raw_r_payload_last_1;
  wire                _zz_raw_r_valid_1;
  reg                 _zz_raw_r_valid_2;
  reg        [31:0]   _zz_raw_r_payload_data_2;
  reg        [3:0]    _zz_raw_r_payload_id_2;
  reg        [1:0]    _zz_raw_r_payload_resp_2;
  reg                 _zz_raw_r_payload_last_2;
  wire                when_Stream_l477_4;

  D2elAxiMerge_Axi4ReadOnlyArbiter reads (
    .io_inputs_0_ar_valid         (io_inputs_0_ar_valid                  ), //i
    .io_inputs_0_ar_ready         (reads_io_inputs_0_ar_ready            ), //o
    .io_inputs_0_ar_payload_addr  (io_inputs_0_ar_payload_addr[31:0]     ), //i
    .io_inputs_0_ar_payload_id    (io_inputs_0_ar_payload_id[2:0]        ), //i
    .io_inputs_0_ar_payload_len   (io_inputs_0_ar_payload_len[7:0]       ), //i
    .io_inputs_0_ar_payload_size  (io_inputs_0_ar_payload_size[2:0]      ), //i
    .io_inputs_0_ar_payload_burst (io_inputs_0_ar_payload_burst[1:0]     ), //i
    .io_inputs_0_ar_payload_cache (io_inputs_0_ar_payload_cache[3:0]     ), //i
    .io_inputs_0_ar_payload_prot  (io_inputs_0_ar_payload_prot[2:0]      ), //i
    .io_inputs_0_r_valid          (reads_io_inputs_0_r_valid             ), //o
    .io_inputs_0_r_ready          (io_inputs_0_r_ready                   ), //i
    .io_inputs_0_r_payload_data   (reads_io_inputs_0_r_payload_data[31:0]), //o
    .io_inputs_0_r_payload_id     (reads_io_inputs_0_r_payload_id[2:0]   ), //o
    .io_inputs_0_r_payload_resp   (reads_io_inputs_0_r_payload_resp[1:0] ), //o
    .io_inputs_0_r_payload_last   (reads_io_inputs_0_r_payload_last      ), //o
    .io_inputs_1_ar_valid         (io_inputs_1_ar_valid                  ), //i
    .io_inputs_1_ar_ready         (reads_io_inputs_1_ar_ready            ), //o
    .io_inputs_1_ar_payload_addr  (io_inputs_1_ar_payload_addr[31:0]     ), //i
    .io_inputs_1_ar_payload_id    (io_inputs_1_ar_payload_id[2:0]        ), //i
    .io_inputs_1_ar_payload_len   (io_inputs_1_ar_payload_len[7:0]       ), //i
    .io_inputs_1_ar_payload_size  (io_inputs_1_ar_payload_size[2:0]      ), //i
    .io_inputs_1_ar_payload_burst (io_inputs_1_ar_payload_burst[1:0]     ), //i
    .io_inputs_1_ar_payload_cache (io_inputs_1_ar_payload_cache[3:0]     ), //i
    .io_inputs_1_ar_payload_prot  (io_inputs_1_ar_payload_prot[2:0]      ), //i
    .io_inputs_1_r_valid          (reads_io_inputs_1_r_valid             ), //o
    .io_inputs_1_r_ready          (io_inputs_1_r_ready                   ), //i
    .io_inputs_1_r_payload_data   (reads_io_inputs_1_r_payload_data[31:0]), //o
    .io_inputs_1_r_payload_id     (reads_io_inputs_1_r_payload_id[2:0]   ), //o
    .io_inputs_1_r_payload_resp   (reads_io_inputs_1_r_payload_resp[1:0] ), //o
    .io_inputs_1_r_payload_last   (reads_io_inputs_1_r_payload_last      ), //o
    .io_output_ar_valid           (reads_io_output_ar_valid              ), //o
    .io_output_ar_ready           (raw_ar_ready                          ), //i
    .io_output_ar_payload_addr    (reads_io_output_ar_payload_addr[31:0] ), //o
    .io_output_ar_payload_id      (reads_io_output_ar_payload_id[3:0]    ), //o
    .io_output_ar_payload_len     (reads_io_output_ar_payload_len[7:0]   ), //o
    .io_output_ar_payload_size    (reads_io_output_ar_payload_size[2:0]  ), //o
    .io_output_ar_payload_burst   (reads_io_output_ar_payload_burst[1:0] ), //o
    .io_output_ar_payload_cache   (reads_io_output_ar_payload_cache[3:0] ), //o
    .io_output_ar_payload_prot    (reads_io_output_ar_payload_prot[2:0]  ), //o
    .io_output_r_valid            (raw_r_valid                           ), //i
    .io_output_r_ready            (reads_io_output_r_ready               ), //o
    .io_output_r_payload_data     (raw_r_payload_data[31:0]              ), //i
    .io_output_r_payload_id       (raw_r_payload_id[3:0]                 ), //i
    .io_output_r_payload_resp     (raw_r_payload_resp[1:0]               ), //i
    .io_output_r_payload_last     (raw_r_payload_last                    ), //i
    .clk                          (clk                                   ), //i
    .reset                        (reset                                 )  //i
  );
  D2elAxiMerge_Axi4WriteOnlyArbiter writes (
    .io_inputs_0_aw_valid         (io_inputs_0_aw_valid                  ), //i
    .io_inputs_0_aw_ready         (writes_io_inputs_0_aw_ready           ), //o
    .io_inputs_0_aw_payload_addr  (io_inputs_0_aw_payload_addr[31:0]     ), //i
    .io_inputs_0_aw_payload_id    (io_inputs_0_aw_payload_id[2:0]        ), //i
    .io_inputs_0_aw_payload_len   (io_inputs_0_aw_payload_len[7:0]       ), //i
    .io_inputs_0_aw_payload_size  (io_inputs_0_aw_payload_size[2:0]      ), //i
    .io_inputs_0_aw_payload_burst (io_inputs_0_aw_payload_burst[1:0]     ), //i
    .io_inputs_0_aw_payload_cache (io_inputs_0_aw_payload_cache[3:0]     ), //i
    .io_inputs_0_aw_payload_prot  (io_inputs_0_aw_payload_prot[2:0]      ), //i
    .io_inputs_0_w_valid          (io_inputs_0_w_valid                   ), //i
    .io_inputs_0_w_ready          (writes_io_inputs_0_w_ready            ), //o
    .io_inputs_0_w_payload_data   (io_inputs_0_w_payload_data[31:0]      ), //i
    .io_inputs_0_w_payload_strb   (io_inputs_0_w_payload_strb[3:0]       ), //i
    .io_inputs_0_w_payload_last   (io_inputs_0_w_payload_last            ), //i
    .io_inputs_0_b_valid          (writes_io_inputs_0_b_valid            ), //o
    .io_inputs_0_b_ready          (io_inputs_0_b_ready                   ), //i
    .io_inputs_0_b_payload_id     (writes_io_inputs_0_b_payload_id[2:0]  ), //o
    .io_inputs_0_b_payload_resp   (writes_io_inputs_0_b_payload_resp[1:0]), //o
    .io_inputs_1_aw_valid         (io_inputs_1_aw_valid                  ), //i
    .io_inputs_1_aw_ready         (writes_io_inputs_1_aw_ready           ), //o
    .io_inputs_1_aw_payload_addr  (io_inputs_1_aw_payload_addr[31:0]     ), //i
    .io_inputs_1_aw_payload_id    (io_inputs_1_aw_payload_id[2:0]        ), //i
    .io_inputs_1_aw_payload_len   (io_inputs_1_aw_payload_len[7:0]       ), //i
    .io_inputs_1_aw_payload_size  (io_inputs_1_aw_payload_size[2:0]      ), //i
    .io_inputs_1_aw_payload_burst (io_inputs_1_aw_payload_burst[1:0]     ), //i
    .io_inputs_1_aw_payload_cache (io_inputs_1_aw_payload_cache[3:0]     ), //i
    .io_inputs_1_aw_payload_prot  (io_inputs_1_aw_payload_prot[2:0]      ), //i
    .io_inputs_1_w_valid          (io_inputs_1_w_valid                   ), //i
    .io_inputs_1_w_ready          (writes_io_inputs_1_w_ready            ), //o
    .io_inputs_1_w_payload_data   (io_inputs_1_w_payload_data[31:0]      ), //i
    .io_inputs_1_w_payload_strb   (io_inputs_1_w_payload_strb[3:0]       ), //i
    .io_inputs_1_w_payload_last   (io_inputs_1_w_payload_last            ), //i
    .io_inputs_1_b_valid          (writes_io_inputs_1_b_valid            ), //o
    .io_inputs_1_b_ready          (io_inputs_1_b_ready                   ), //i
    .io_inputs_1_b_payload_id     (writes_io_inputs_1_b_payload_id[2:0]  ), //o
    .io_inputs_1_b_payload_resp   (writes_io_inputs_1_b_payload_resp[1:0]), //o
    .io_output_aw_valid           (writes_io_output_aw_valid             ), //o
    .io_output_aw_ready           (raw_aw_ready                          ), //i
    .io_output_aw_payload_addr    (writes_io_output_aw_payload_addr[31:0]), //o
    .io_output_aw_payload_id      (writes_io_output_aw_payload_id[3:0]   ), //o
    .io_output_aw_payload_len     (writes_io_output_aw_payload_len[7:0]  ), //o
    .io_output_aw_payload_size    (writes_io_output_aw_payload_size[2:0] ), //o
    .io_output_aw_payload_burst   (writes_io_output_aw_payload_burst[1:0]), //o
    .io_output_aw_payload_cache   (writes_io_output_aw_payload_cache[3:0]), //o
    .io_output_aw_payload_prot    (writes_io_output_aw_payload_prot[2:0] ), //o
    .io_output_w_valid            (writes_io_output_w_valid              ), //o
    .io_output_w_ready            (raw_w_ready                           ), //i
    .io_output_w_payload_data     (writes_io_output_w_payload_data[31:0] ), //o
    .io_output_w_payload_strb     (writes_io_output_w_payload_strb[3:0]  ), //o
    .io_output_w_payload_last     (writes_io_output_w_payload_last       ), //o
    .io_output_b_valid            (raw_b_valid                           ), //i
    .io_output_b_ready            (writes_io_output_b_ready              ), //o
    .io_output_b_payload_id       (raw_b_payload_id[3:0]                 ), //i
    .io_output_b_payload_resp     (raw_b_payload_resp[1:0]               ), //i
    .clk                          (clk                                   ), //i
    .reset                        (reset                                 )  //i
  );
  assign io_inputs_0_ar_ready = reads_io_inputs_0_ar_ready;
  assign io_inputs_0_r_valid = reads_io_inputs_0_r_valid;
  assign io_inputs_0_r_payload_data = reads_io_inputs_0_r_payload_data;
  assign io_inputs_0_r_payload_id = reads_io_inputs_0_r_payload_id;
  assign io_inputs_0_r_payload_resp = reads_io_inputs_0_r_payload_resp;
  assign io_inputs_0_r_payload_last = reads_io_inputs_0_r_payload_last;
  assign io_inputs_0_aw_ready = writes_io_inputs_0_aw_ready;
  assign io_inputs_0_w_ready = writes_io_inputs_0_w_ready;
  assign io_inputs_0_b_valid = writes_io_inputs_0_b_valid;
  assign io_inputs_0_b_payload_id = writes_io_inputs_0_b_payload_id;
  assign io_inputs_0_b_payload_resp = writes_io_inputs_0_b_payload_resp;
  assign io_inputs_1_ar_ready = reads_io_inputs_1_ar_ready;
  assign io_inputs_1_r_valid = reads_io_inputs_1_r_valid;
  assign io_inputs_1_r_payload_data = reads_io_inputs_1_r_payload_data;
  assign io_inputs_1_r_payload_id = reads_io_inputs_1_r_payload_id;
  assign io_inputs_1_r_payload_resp = reads_io_inputs_1_r_payload_resp;
  assign io_inputs_1_r_payload_last = reads_io_inputs_1_r_payload_last;
  assign io_inputs_1_aw_ready = writes_io_inputs_1_aw_ready;
  assign io_inputs_1_w_ready = writes_io_inputs_1_w_ready;
  assign io_inputs_1_b_valid = writes_io_inputs_1_b_valid;
  assign io_inputs_1_b_payload_id = writes_io_inputs_1_b_payload_id;
  assign io_inputs_1_b_payload_resp = writes_io_inputs_1_b_payload_resp;
  assign raw_ar_valid = reads_io_output_ar_valid;
  assign raw_ar_payload_addr = reads_io_output_ar_payload_addr;
  assign raw_ar_payload_id = reads_io_output_ar_payload_id;
  assign raw_ar_payload_len = reads_io_output_ar_payload_len;
  assign raw_ar_payload_size = reads_io_output_ar_payload_size;
  assign raw_ar_payload_burst = reads_io_output_ar_payload_burst;
  assign raw_ar_payload_cache = reads_io_output_ar_payload_cache;
  assign raw_ar_payload_prot = reads_io_output_ar_payload_prot;
  assign raw_r_ready = reads_io_output_r_ready;
  assign raw_aw_valid = writes_io_output_aw_valid;
  assign raw_aw_payload_addr = writes_io_output_aw_payload_addr;
  assign raw_aw_payload_id = writes_io_output_aw_payload_id;
  assign raw_aw_payload_len = writes_io_output_aw_payload_len;
  assign raw_aw_payload_size = writes_io_output_aw_payload_size;
  assign raw_aw_payload_burst = writes_io_output_aw_payload_burst;
  assign raw_aw_payload_cache = writes_io_output_aw_payload_cache;
  assign raw_aw_payload_prot = writes_io_output_aw_payload_prot;
  assign raw_w_valid = writes_io_output_w_valid;
  assign raw_w_payload_data = writes_io_output_w_payload_data;
  assign raw_w_payload_strb = writes_io_output_w_payload_strb;
  assign raw_w_payload_last = writes_io_output_w_payload_last;
  assign raw_b_ready = writes_io_output_b_ready;
  assign raw_aw_ready = raw_aw_rValidN;
  assign raw_aw_s2mPipe_valid = (raw_aw_valid || (! raw_aw_rValidN));
  assign raw_aw_s2mPipe_payload_addr = (raw_aw_rValidN ? raw_aw_payload_addr : raw_aw_rData_addr);
  assign raw_aw_s2mPipe_payload_id = (raw_aw_rValidN ? raw_aw_payload_id : raw_aw_rData_id);
  assign raw_aw_s2mPipe_payload_len = (raw_aw_rValidN ? raw_aw_payload_len : raw_aw_rData_len);
  assign raw_aw_s2mPipe_payload_size = (raw_aw_rValidN ? raw_aw_payload_size : raw_aw_rData_size);
  assign raw_aw_s2mPipe_payload_burst = (raw_aw_rValidN ? raw_aw_payload_burst : raw_aw_rData_burst);
  assign raw_aw_s2mPipe_payload_cache = (raw_aw_rValidN ? raw_aw_payload_cache : raw_aw_rData_cache);
  assign raw_aw_s2mPipe_payload_prot = (raw_aw_rValidN ? raw_aw_payload_prot : raw_aw_rData_prot);
  always @(*) begin
    raw_aw_s2mPipe_ready = raw_aw_s2mPipe_m2sPipe_ready;
    if(when_Stream_l477) begin
      raw_aw_s2mPipe_ready = 1'b1;
    end
  end

  assign when_Stream_l477 = (! raw_aw_s2mPipe_m2sPipe_valid);
  assign raw_aw_s2mPipe_m2sPipe_valid = raw_aw_s2mPipe_rValid;
  assign raw_aw_s2mPipe_m2sPipe_payload_addr = raw_aw_s2mPipe_rData_addr;
  assign raw_aw_s2mPipe_m2sPipe_payload_id = raw_aw_s2mPipe_rData_id;
  assign raw_aw_s2mPipe_m2sPipe_payload_len = raw_aw_s2mPipe_rData_len;
  assign raw_aw_s2mPipe_m2sPipe_payload_size = raw_aw_s2mPipe_rData_size;
  assign raw_aw_s2mPipe_m2sPipe_payload_burst = raw_aw_s2mPipe_rData_burst;
  assign raw_aw_s2mPipe_m2sPipe_payload_cache = raw_aw_s2mPipe_rData_cache;
  assign raw_aw_s2mPipe_m2sPipe_payload_prot = raw_aw_s2mPipe_rData_prot;
  assign raw_aw_s2mPipe_m2sPipe_ready = io_output_aw_ready;
  assign raw_w_ready = raw_w_rValidN;
  assign raw_w_s2mPipe_valid = (raw_w_valid || (! raw_w_rValidN));
  assign raw_w_s2mPipe_payload_data = (raw_w_rValidN ? raw_w_payload_data : raw_w_rData_data);
  assign raw_w_s2mPipe_payload_strb = (raw_w_rValidN ? raw_w_payload_strb : raw_w_rData_strb);
  assign raw_w_s2mPipe_payload_last = (raw_w_rValidN ? raw_w_payload_last : raw_w_rData_last);
  always @(*) begin
    raw_w_s2mPipe_ready = raw_w_s2mPipe_m2sPipe_ready;
    if(when_Stream_l477_1) begin
      raw_w_s2mPipe_ready = 1'b1;
    end
  end

  assign when_Stream_l477_1 = (! raw_w_s2mPipe_m2sPipe_valid);
  assign raw_w_s2mPipe_m2sPipe_valid = raw_w_s2mPipe_rValid;
  assign raw_w_s2mPipe_m2sPipe_payload_data = raw_w_s2mPipe_rData_data;
  assign raw_w_s2mPipe_m2sPipe_payload_strb = raw_w_s2mPipe_rData_strb;
  assign raw_w_s2mPipe_m2sPipe_payload_last = raw_w_s2mPipe_rData_last;
  assign raw_w_s2mPipe_m2sPipe_ready = io_output_w_ready;
  assign _zz_io_output_b_ready = _zz_io_output_b_ready_1;
  always @(*) begin
    _zz_1 = raw_b_ready;
    if(when_Stream_l477_2) begin
      _zz_1 = 1'b1;
    end
  end

  assign when_Stream_l477_2 = (! _zz_raw_b_valid_1);
  assign _zz_raw_b_valid_1 = _zz_raw_b_valid_2;
  assign raw_b_valid = _zz_raw_b_valid_1;
  assign raw_b_payload_id = _zz_raw_b_payload_id_2;
  assign raw_b_payload_resp = _zz_raw_b_payload_resp_2;
  assign raw_ar_ready = raw_ar_rValidN;
  assign raw_ar_s2mPipe_valid = (raw_ar_valid || (! raw_ar_rValidN));
  assign raw_ar_s2mPipe_payload_addr = (raw_ar_rValidN ? raw_ar_payload_addr : raw_ar_rData_addr);
  assign raw_ar_s2mPipe_payload_id = (raw_ar_rValidN ? raw_ar_payload_id : raw_ar_rData_id);
  assign raw_ar_s2mPipe_payload_len = (raw_ar_rValidN ? raw_ar_payload_len : raw_ar_rData_len);
  assign raw_ar_s2mPipe_payload_size = (raw_ar_rValidN ? raw_ar_payload_size : raw_ar_rData_size);
  assign raw_ar_s2mPipe_payload_burst = (raw_ar_rValidN ? raw_ar_payload_burst : raw_ar_rData_burst);
  assign raw_ar_s2mPipe_payload_cache = (raw_ar_rValidN ? raw_ar_payload_cache : raw_ar_rData_cache);
  assign raw_ar_s2mPipe_payload_prot = (raw_ar_rValidN ? raw_ar_payload_prot : raw_ar_rData_prot);
  always @(*) begin
    raw_ar_s2mPipe_ready = raw_ar_s2mPipe_m2sPipe_ready;
    if(when_Stream_l477_3) begin
      raw_ar_s2mPipe_ready = 1'b1;
    end
  end

  assign when_Stream_l477_3 = (! raw_ar_s2mPipe_m2sPipe_valid);
  assign raw_ar_s2mPipe_m2sPipe_valid = raw_ar_s2mPipe_rValid;
  assign raw_ar_s2mPipe_m2sPipe_payload_addr = raw_ar_s2mPipe_rData_addr;
  assign raw_ar_s2mPipe_m2sPipe_payload_id = raw_ar_s2mPipe_rData_id;
  assign raw_ar_s2mPipe_m2sPipe_payload_len = raw_ar_s2mPipe_rData_len;
  assign raw_ar_s2mPipe_m2sPipe_payload_size = raw_ar_s2mPipe_rData_size;
  assign raw_ar_s2mPipe_m2sPipe_payload_burst = raw_ar_s2mPipe_rData_burst;
  assign raw_ar_s2mPipe_m2sPipe_payload_cache = raw_ar_s2mPipe_rData_cache;
  assign raw_ar_s2mPipe_m2sPipe_payload_prot = raw_ar_s2mPipe_rData_prot;
  assign raw_ar_s2mPipe_m2sPipe_ready = io_output_ar_ready;
  assign _zz_io_output_r_ready = _zz_io_output_r_ready_1;
  always @(*) begin
    _zz_2 = raw_r_ready;
    if(when_Stream_l477_4) begin
      _zz_2 = 1'b1;
    end
  end

  assign when_Stream_l477_4 = (! _zz_raw_r_valid_1);
  assign _zz_raw_r_valid_1 = _zz_raw_r_valid_2;
  assign raw_r_valid = _zz_raw_r_valid_1;
  assign raw_r_payload_data = _zz_raw_r_payload_data_2;
  assign raw_r_payload_id = _zz_raw_r_payload_id_2;
  assign raw_r_payload_resp = _zz_raw_r_payload_resp_2;
  assign raw_r_payload_last = _zz_raw_r_payload_last_2;
  assign io_output_ar_valid = raw_ar_s2mPipe_m2sPipe_valid;
  assign io_output_ar_payload_addr = raw_ar_s2mPipe_m2sPipe_payload_addr;
  assign io_output_ar_payload_id = raw_ar_s2mPipe_m2sPipe_payload_id;
  assign io_output_ar_payload_len = raw_ar_s2mPipe_m2sPipe_payload_len;
  assign io_output_ar_payload_size = raw_ar_s2mPipe_m2sPipe_payload_size;
  assign io_output_ar_payload_burst = raw_ar_s2mPipe_m2sPipe_payload_burst;
  assign io_output_ar_payload_cache = raw_ar_s2mPipe_m2sPipe_payload_cache;
  assign io_output_ar_payload_prot = raw_ar_s2mPipe_m2sPipe_payload_prot;
  assign io_output_aw_valid = raw_aw_s2mPipe_m2sPipe_valid;
  assign io_output_aw_payload_addr = raw_aw_s2mPipe_m2sPipe_payload_addr;
  assign io_output_aw_payload_id = raw_aw_s2mPipe_m2sPipe_payload_id;
  assign io_output_aw_payload_len = raw_aw_s2mPipe_m2sPipe_payload_len;
  assign io_output_aw_payload_size = raw_aw_s2mPipe_m2sPipe_payload_size;
  assign io_output_aw_payload_burst = raw_aw_s2mPipe_m2sPipe_payload_burst;
  assign io_output_aw_payload_cache = raw_aw_s2mPipe_m2sPipe_payload_cache;
  assign io_output_aw_payload_prot = raw_aw_s2mPipe_m2sPipe_payload_prot;
  assign io_output_w_valid = raw_w_s2mPipe_m2sPipe_valid;
  assign io_output_w_payload_data = raw_w_s2mPipe_m2sPipe_payload_data;
  assign io_output_w_payload_strb = raw_w_s2mPipe_m2sPipe_payload_strb;
  assign io_output_w_payload_last = raw_w_s2mPipe_m2sPipe_payload_last;
  assign _zz_raw_r_valid = io_output_r_valid;
  assign io_output_r_ready = _zz_io_output_r_ready;
  assign _zz_raw_r_payload_data = io_output_r_payload_data;
  assign _zz_raw_r_payload_last = io_output_r_payload_last;
  assign _zz_raw_r_payload_id = io_output_r_payload_id;
  assign _zz_raw_r_payload_resp = io_output_r_payload_resp;
  assign _zz_raw_b_valid = io_output_b_valid;
  assign io_output_b_ready = _zz_io_output_b_ready;
  assign _zz_raw_b_payload_id = io_output_b_payload_id;
  assign _zz_raw_b_payload_resp = io_output_b_payload_resp;
  always @(posedge clk or posedge reset) begin
    if(reset) begin
      raw_aw_rValidN <= 1'b1;
      raw_aw_s2mPipe_rValid <= 1'b0;
      raw_w_rValidN <= 1'b1;
      raw_w_s2mPipe_rValid <= 1'b0;
      _zz_io_output_b_ready_1 <= 1'b1;
      _zz_raw_b_valid_2 <= 1'b0;
      raw_ar_rValidN <= 1'b1;
      raw_ar_s2mPipe_rValid <= 1'b0;
      _zz_io_output_r_ready_1 <= 1'b1;
      _zz_raw_r_valid_2 <= 1'b0;
    end else begin
      if(raw_aw_valid) begin
        raw_aw_rValidN <= 1'b0;
      end
      if(raw_aw_s2mPipe_ready) begin
        raw_aw_rValidN <= 1'b1;
      end
      if(raw_aw_s2mPipe_ready) begin
        raw_aw_s2mPipe_rValid <= raw_aw_s2mPipe_valid;
      end
      if(raw_w_valid) begin
        raw_w_rValidN <= 1'b0;
      end
      if(raw_w_s2mPipe_ready) begin
        raw_w_rValidN <= 1'b1;
      end
      if(raw_w_s2mPipe_ready) begin
        raw_w_s2mPipe_rValid <= raw_w_s2mPipe_valid;
      end
      if(_zz_raw_b_valid) begin
        _zz_io_output_b_ready_1 <= 1'b0;
      end
      if(_zz_1) begin
        _zz_io_output_b_ready_1 <= 1'b1;
      end
      if(_zz_1) begin
        _zz_raw_b_valid_2 <= (_zz_raw_b_valid || (! _zz_io_output_b_ready_1));
      end
      if(raw_ar_valid) begin
        raw_ar_rValidN <= 1'b0;
      end
      if(raw_ar_s2mPipe_ready) begin
        raw_ar_rValidN <= 1'b1;
      end
      if(raw_ar_s2mPipe_ready) begin
        raw_ar_s2mPipe_rValid <= raw_ar_s2mPipe_valid;
      end
      if(_zz_raw_r_valid) begin
        _zz_io_output_r_ready_1 <= 1'b0;
      end
      if(_zz_2) begin
        _zz_io_output_r_ready_1 <= 1'b1;
      end
      if(_zz_2) begin
        _zz_raw_r_valid_2 <= (_zz_raw_r_valid || (! _zz_io_output_r_ready_1));
      end
    end
  end

  always @(posedge clk) begin
    if(raw_aw_ready) begin
      raw_aw_rData_addr <= raw_aw_payload_addr;
      raw_aw_rData_id <= raw_aw_payload_id;
      raw_aw_rData_len <= raw_aw_payload_len;
      raw_aw_rData_size <= raw_aw_payload_size;
      raw_aw_rData_burst <= raw_aw_payload_burst;
      raw_aw_rData_cache <= raw_aw_payload_cache;
      raw_aw_rData_prot <= raw_aw_payload_prot;
    end
    if(raw_aw_s2mPipe_ready) begin
      raw_aw_s2mPipe_rData_addr <= raw_aw_s2mPipe_payload_addr;
      raw_aw_s2mPipe_rData_id <= raw_aw_s2mPipe_payload_id;
      raw_aw_s2mPipe_rData_len <= raw_aw_s2mPipe_payload_len;
      raw_aw_s2mPipe_rData_size <= raw_aw_s2mPipe_payload_size;
      raw_aw_s2mPipe_rData_burst <= raw_aw_s2mPipe_payload_burst;
      raw_aw_s2mPipe_rData_cache <= raw_aw_s2mPipe_payload_cache;
      raw_aw_s2mPipe_rData_prot <= raw_aw_s2mPipe_payload_prot;
    end
    if(raw_w_ready) begin
      raw_w_rData_data <= raw_w_payload_data;
      raw_w_rData_strb <= raw_w_payload_strb;
      raw_w_rData_last <= raw_w_payload_last;
    end
    if(raw_w_s2mPipe_ready) begin
      raw_w_s2mPipe_rData_data <= raw_w_s2mPipe_payload_data;
      raw_w_s2mPipe_rData_strb <= raw_w_s2mPipe_payload_strb;
      raw_w_s2mPipe_rData_last <= raw_w_s2mPipe_payload_last;
    end
    if(_zz_io_output_b_ready) begin
      _zz_raw_b_payload_id_1 <= _zz_raw_b_payload_id;
      _zz_raw_b_payload_resp_1 <= _zz_raw_b_payload_resp;
    end
    if(_zz_1) begin
      _zz_raw_b_payload_id_2 <= (_zz_io_output_b_ready_1 ? _zz_raw_b_payload_id : _zz_raw_b_payload_id_1);
      _zz_raw_b_payload_resp_2 <= (_zz_io_output_b_ready_1 ? _zz_raw_b_payload_resp : _zz_raw_b_payload_resp_1);
    end
    if(raw_ar_ready) begin
      raw_ar_rData_addr <= raw_ar_payload_addr;
      raw_ar_rData_id <= raw_ar_payload_id;
      raw_ar_rData_len <= raw_ar_payload_len;
      raw_ar_rData_size <= raw_ar_payload_size;
      raw_ar_rData_burst <= raw_ar_payload_burst;
      raw_ar_rData_cache <= raw_ar_payload_cache;
      raw_ar_rData_prot <= raw_ar_payload_prot;
    end
    if(raw_ar_s2mPipe_ready) begin
      raw_ar_s2mPipe_rData_addr <= raw_ar_s2mPipe_payload_addr;
      raw_ar_s2mPipe_rData_id <= raw_ar_s2mPipe_payload_id;
      raw_ar_s2mPipe_rData_len <= raw_ar_s2mPipe_payload_len;
      raw_ar_s2mPipe_rData_size <= raw_ar_s2mPipe_payload_size;
      raw_ar_s2mPipe_rData_burst <= raw_ar_s2mPipe_payload_burst;
      raw_ar_s2mPipe_rData_cache <= raw_ar_s2mPipe_payload_cache;
      raw_ar_s2mPipe_rData_prot <= raw_ar_s2mPipe_payload_prot;
    end
    if(_zz_io_output_r_ready) begin
      _zz_raw_r_payload_data_1 <= _zz_raw_r_payload_data;
      _zz_raw_r_payload_id_1 <= _zz_raw_r_payload_id;
      _zz_raw_r_payload_resp_1 <= _zz_raw_r_payload_resp;
      _zz_raw_r_payload_last_1 <= _zz_raw_r_payload_last;
    end
    if(_zz_2) begin
      _zz_raw_r_payload_data_2 <= (_zz_io_output_r_ready_1 ? _zz_raw_r_payload_data : _zz_raw_r_payload_data_1);
      _zz_raw_r_payload_id_2 <= (_zz_io_output_r_ready_1 ? _zz_raw_r_payload_id : _zz_raw_r_payload_id_1);
      _zz_raw_r_payload_resp_2 <= (_zz_io_output_r_ready_1 ? _zz_raw_r_payload_resp : _zz_raw_r_payload_resp_1);
      _zz_raw_r_payload_last_2 <= (_zz_io_output_r_ready_1 ? _zz_raw_r_payload_last : _zz_raw_r_payload_last_1);
    end
  end


endmodule

module D2elAxiMerge_Axi4WriteOnlyArbiter (
  input  wire          io_inputs_0_aw_valid,
  output wire          io_inputs_0_aw_ready,
  input  wire [31:0]   io_inputs_0_aw_payload_addr,
  input  wire [2:0]    io_inputs_0_aw_payload_id,
  input  wire [7:0]    io_inputs_0_aw_payload_len,
  input  wire [2:0]    io_inputs_0_aw_payload_size,
  input  wire [1:0]    io_inputs_0_aw_payload_burst,
  input  wire [3:0]    io_inputs_0_aw_payload_cache,
  input  wire [2:0]    io_inputs_0_aw_payload_prot,
  input  wire          io_inputs_0_w_valid,
  output wire          io_inputs_0_w_ready,
  input  wire [31:0]   io_inputs_0_w_payload_data,
  input  wire [3:0]    io_inputs_0_w_payload_strb,
  input  wire          io_inputs_0_w_payload_last,
  output wire          io_inputs_0_b_valid,
  input  wire          io_inputs_0_b_ready,
  output wire [2:0]    io_inputs_0_b_payload_id,
  output wire [1:0]    io_inputs_0_b_payload_resp,
  input  wire          io_inputs_1_aw_valid,
  output wire          io_inputs_1_aw_ready,
  input  wire [31:0]   io_inputs_1_aw_payload_addr,
  input  wire [2:0]    io_inputs_1_aw_payload_id,
  input  wire [7:0]    io_inputs_1_aw_payload_len,
  input  wire [2:0]    io_inputs_1_aw_payload_size,
  input  wire [1:0]    io_inputs_1_aw_payload_burst,
  input  wire [3:0]    io_inputs_1_aw_payload_cache,
  input  wire [2:0]    io_inputs_1_aw_payload_prot,
  input  wire          io_inputs_1_w_valid,
  output wire          io_inputs_1_w_ready,
  input  wire [31:0]   io_inputs_1_w_payload_data,
  input  wire [3:0]    io_inputs_1_w_payload_strb,
  input  wire          io_inputs_1_w_payload_last,
  output wire          io_inputs_1_b_valid,
  input  wire          io_inputs_1_b_ready,
  output wire [2:0]    io_inputs_1_b_payload_id,
  output wire [1:0]    io_inputs_1_b_payload_resp,
  output wire          io_output_aw_valid,
  input  wire          io_output_aw_ready,
  output wire [31:0]   io_output_aw_payload_addr,
  output wire [3:0]    io_output_aw_payload_id,
  output wire [7:0]    io_output_aw_payload_len,
  output wire [2:0]    io_output_aw_payload_size,
  output wire [1:0]    io_output_aw_payload_burst,
  output wire [3:0]    io_output_aw_payload_cache,
  output wire [2:0]    io_output_aw_payload_prot,
  output wire          io_output_w_valid,
  input  wire          io_output_w_ready,
  output wire [31:0]   io_output_w_payload_data,
  output wire [3:0]    io_output_w_payload_strb,
  output wire          io_output_w_payload_last,
  input  wire          io_output_b_valid,
  output wire          io_output_b_ready,
  input  wire [3:0]    io_output_b_payload_id,
  input  wire [1:0]    io_output_b_payload_resp,
  input  wire          clk,
  input  wire          reset
);

  wire                cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_ready;
  wire                cmdArbiter_io_inputs_0_ready;
  wire                cmdArbiter_io_inputs_1_ready;
  wire                cmdArbiter_io_output_valid;
  wire       [31:0]   cmdArbiter_io_output_payload_addr;
  wire       [2:0]    cmdArbiter_io_output_payload_id;
  wire       [7:0]    cmdArbiter_io_output_payload_len;
  wire       [2:0]    cmdArbiter_io_output_payload_size;
  wire       [1:0]    cmdArbiter_io_output_payload_burst;
  wire       [3:0]    cmdArbiter_io_output_payload_cache;
  wire       [2:0]    cmdArbiter_io_output_payload_prot;
  wire       [0:0]    cmdArbiter_io_chosen;
  wire       [1:0]    cmdArbiter_io_chosenOH;
  wire                cmdArbiter_io_output_fork2_io_input_ready;
  wire                cmdArbiter_io_output_fork2_io_outputs_0_valid;
  wire       [31:0]   cmdArbiter_io_output_fork2_io_outputs_0_payload_addr;
  wire       [2:0]    cmdArbiter_io_output_fork2_io_outputs_0_payload_id;
  wire       [7:0]    cmdArbiter_io_output_fork2_io_outputs_0_payload_len;
  wire       [2:0]    cmdArbiter_io_output_fork2_io_outputs_0_payload_size;
  wire       [1:0]    cmdArbiter_io_output_fork2_io_outputs_0_payload_burst;
  wire       [3:0]    cmdArbiter_io_output_fork2_io_outputs_0_payload_cache;
  wire       [2:0]    cmdArbiter_io_output_fork2_io_outputs_0_payload_prot;
  wire                cmdArbiter_io_output_fork2_io_outputs_1_valid;
  wire       [31:0]   cmdArbiter_io_output_fork2_io_outputs_1_payload_addr;
  wire       [2:0]    cmdArbiter_io_output_fork2_io_outputs_1_payload_id;
  wire       [7:0]    cmdArbiter_io_output_fork2_io_outputs_1_payload_len;
  wire       [2:0]    cmdArbiter_io_output_fork2_io_outputs_1_payload_size;
  wire       [1:0]    cmdArbiter_io_output_fork2_io_outputs_1_payload_burst;
  wire       [3:0]    cmdArbiter_io_output_fork2_io_outputs_1_payload_cache;
  wire       [2:0]    cmdArbiter_io_output_fork2_io_outputs_1_payload_prot;
  wire                cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_push_ready;
  wire                cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_valid;
  wire       [0:0]    cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_payload;
  wire       [1:0]    cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_occupancy;
  wire       [1:0]    cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_availability;
  reg                 _zz_io_output_w_valid;
  reg        [31:0]   _zz_io_output_w_payload_data;
  reg        [3:0]    _zz_io_output_w_payload_strb;
  reg                 _zz_io_output_w_payload_last;
  reg                 _zz_io_output_b_ready;
  wire                cmdArbiter_io_output_fork2_io_outputs_1_translated_valid;
  wire                cmdArbiter_io_output_fork2_io_outputs_1_translated_ready;
  wire       [0:0]    cmdArbiter_io_output_fork2_io_outputs_1_translated_payload;
  wire                io_output_w_fire;
  wire       [0:0]    writeRspIndex;
  wire                writeRspSels_0;
  wire                writeRspSels_1;

  D2elAxiMerge_StreamArbiter cmdArbiter (
    .io_inputs_0_valid         (io_inputs_0_aw_valid                     ), //i
    .io_inputs_0_ready         (cmdArbiter_io_inputs_0_ready             ), //o
    .io_inputs_0_payload_addr  (io_inputs_0_aw_payload_addr[31:0]        ), //i
    .io_inputs_0_payload_id    (io_inputs_0_aw_payload_id[2:0]           ), //i
    .io_inputs_0_payload_len   (io_inputs_0_aw_payload_len[7:0]          ), //i
    .io_inputs_0_payload_size  (io_inputs_0_aw_payload_size[2:0]         ), //i
    .io_inputs_0_payload_burst (io_inputs_0_aw_payload_burst[1:0]        ), //i
    .io_inputs_0_payload_cache (io_inputs_0_aw_payload_cache[3:0]        ), //i
    .io_inputs_0_payload_prot  (io_inputs_0_aw_payload_prot[2:0]         ), //i
    .io_inputs_1_valid         (io_inputs_1_aw_valid                     ), //i
    .io_inputs_1_ready         (cmdArbiter_io_inputs_1_ready             ), //o
    .io_inputs_1_payload_addr  (io_inputs_1_aw_payload_addr[31:0]        ), //i
    .io_inputs_1_payload_id    (io_inputs_1_aw_payload_id[2:0]           ), //i
    .io_inputs_1_payload_len   (io_inputs_1_aw_payload_len[7:0]          ), //i
    .io_inputs_1_payload_size  (io_inputs_1_aw_payload_size[2:0]         ), //i
    .io_inputs_1_payload_burst (io_inputs_1_aw_payload_burst[1:0]        ), //i
    .io_inputs_1_payload_cache (io_inputs_1_aw_payload_cache[3:0]        ), //i
    .io_inputs_1_payload_prot  (io_inputs_1_aw_payload_prot[2:0]         ), //i
    .io_output_valid           (cmdArbiter_io_output_valid               ), //o
    .io_output_ready           (cmdArbiter_io_output_fork2_io_input_ready), //i
    .io_output_payload_addr    (cmdArbiter_io_output_payload_addr[31:0]  ), //o
    .io_output_payload_id      (cmdArbiter_io_output_payload_id[2:0]     ), //o
    .io_output_payload_len     (cmdArbiter_io_output_payload_len[7:0]    ), //o
    .io_output_payload_size    (cmdArbiter_io_output_payload_size[2:0]   ), //o
    .io_output_payload_burst   (cmdArbiter_io_output_payload_burst[1:0]  ), //o
    .io_output_payload_cache   (cmdArbiter_io_output_payload_cache[3:0]  ), //o
    .io_output_payload_prot    (cmdArbiter_io_output_payload_prot[2:0]   ), //o
    .io_chosen                 (cmdArbiter_io_chosen                     ), //o
    .io_chosenOH               (cmdArbiter_io_chosenOH[1:0]              ), //o
    .clk                       (clk                                      ), //i
    .reset                     (reset                                    )  //i
  );
  D2elAxiMerge_StreamFork cmdArbiter_io_output_fork2 (
    .io_input_valid             (cmdArbiter_io_output_valid                                ), //i
    .io_input_ready             (cmdArbiter_io_output_fork2_io_input_ready                 ), //o
    .io_input_payload_addr      (cmdArbiter_io_output_payload_addr[31:0]                   ), //i
    .io_input_payload_id        (cmdArbiter_io_output_payload_id[2:0]                      ), //i
    .io_input_payload_len       (cmdArbiter_io_output_payload_len[7:0]                     ), //i
    .io_input_payload_size      (cmdArbiter_io_output_payload_size[2:0]                    ), //i
    .io_input_payload_burst     (cmdArbiter_io_output_payload_burst[1:0]                   ), //i
    .io_input_payload_cache     (cmdArbiter_io_output_payload_cache[3:0]                   ), //i
    .io_input_payload_prot      (cmdArbiter_io_output_payload_prot[2:0]                    ), //i
    .io_outputs_0_valid         (cmdArbiter_io_output_fork2_io_outputs_0_valid             ), //o
    .io_outputs_0_ready         (io_output_aw_ready                                        ), //i
    .io_outputs_0_payload_addr  (cmdArbiter_io_output_fork2_io_outputs_0_payload_addr[31:0]), //o
    .io_outputs_0_payload_id    (cmdArbiter_io_output_fork2_io_outputs_0_payload_id[2:0]   ), //o
    .io_outputs_0_payload_len   (cmdArbiter_io_output_fork2_io_outputs_0_payload_len[7:0]  ), //o
    .io_outputs_0_payload_size  (cmdArbiter_io_output_fork2_io_outputs_0_payload_size[2:0] ), //o
    .io_outputs_0_payload_burst (cmdArbiter_io_output_fork2_io_outputs_0_payload_burst[1:0]), //o
    .io_outputs_0_payload_cache (cmdArbiter_io_output_fork2_io_outputs_0_payload_cache[3:0]), //o
    .io_outputs_0_payload_prot  (cmdArbiter_io_output_fork2_io_outputs_0_payload_prot[2:0] ), //o
    .io_outputs_1_valid         (cmdArbiter_io_output_fork2_io_outputs_1_valid             ), //o
    .io_outputs_1_ready         (cmdArbiter_io_output_fork2_io_outputs_1_translated_ready  ), //i
    .io_outputs_1_payload_addr  (cmdArbiter_io_output_fork2_io_outputs_1_payload_addr[31:0]), //o
    .io_outputs_1_payload_id    (cmdArbiter_io_output_fork2_io_outputs_1_payload_id[2:0]   ), //o
    .io_outputs_1_payload_len   (cmdArbiter_io_output_fork2_io_outputs_1_payload_len[7:0]  ), //o
    .io_outputs_1_payload_size  (cmdArbiter_io_output_fork2_io_outputs_1_payload_size[2:0] ), //o
    .io_outputs_1_payload_burst (cmdArbiter_io_output_fork2_io_outputs_1_payload_burst[1:0]), //o
    .io_outputs_1_payload_cache (cmdArbiter_io_output_fork2_io_outputs_1_payload_cache[3:0]), //o
    .io_outputs_1_payload_prot  (cmdArbiter_io_output_fork2_io_outputs_1_payload_prot[2:0] ), //o
    .clk                        (clk                                                       ), //i
    .reset                      (reset                                                     )  //i
  );
  D2elAxiMerge_StreamFifoLowLatency cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo (
    .io_push_valid   (cmdArbiter_io_output_fork2_io_outputs_1_translated_valid                    ), //i
    .io_push_ready   (cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_push_ready       ), //o
    .io_push_payload (cmdArbiter_io_output_fork2_io_outputs_1_translated_payload                  ), //i
    .io_pop_valid    (cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_valid        ), //o
    .io_pop_ready    (cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_ready        ), //i
    .io_pop_payload  (cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_payload      ), //o
    .io_flush        (1'b0                                                                        ), //i
    .io_occupancy    (cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_occupancy[1:0]   ), //o
    .io_availability (cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_availability[1:0]), //o
    .clk             (clk                                                                         ), //i
    .reset           (reset                                                                       )  //i
  );
  always @(*) begin
    case(cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_payload)
      1'b0 : begin
        _zz_io_output_w_valid = io_inputs_0_w_valid;
        _zz_io_output_w_payload_data = io_inputs_0_w_payload_data;
        _zz_io_output_w_payload_strb = io_inputs_0_w_payload_strb;
        _zz_io_output_w_payload_last = io_inputs_0_w_payload_last;
      end
      default : begin
        _zz_io_output_w_valid = io_inputs_1_w_valid;
        _zz_io_output_w_payload_data = io_inputs_1_w_payload_data;
        _zz_io_output_w_payload_strb = io_inputs_1_w_payload_strb;
        _zz_io_output_w_payload_last = io_inputs_1_w_payload_last;
      end
    endcase
  end

  always @(*) begin
    case(writeRspIndex)
      1'b0 : _zz_io_output_b_ready = io_inputs_0_b_ready;
      default : _zz_io_output_b_ready = io_inputs_1_b_ready;
    endcase
  end

  assign io_inputs_0_aw_ready = cmdArbiter_io_inputs_0_ready;
  assign io_inputs_1_aw_ready = cmdArbiter_io_inputs_1_ready;
  assign io_output_aw_valid = cmdArbiter_io_output_fork2_io_outputs_0_valid;
  assign io_output_aw_payload_addr = cmdArbiter_io_output_fork2_io_outputs_0_payload_addr;
  assign io_output_aw_payload_len = cmdArbiter_io_output_fork2_io_outputs_0_payload_len;
  assign io_output_aw_payload_size = cmdArbiter_io_output_fork2_io_outputs_0_payload_size;
  assign io_output_aw_payload_burst = cmdArbiter_io_output_fork2_io_outputs_0_payload_burst;
  assign io_output_aw_payload_cache = cmdArbiter_io_output_fork2_io_outputs_0_payload_cache;
  assign io_output_aw_payload_prot = cmdArbiter_io_output_fork2_io_outputs_0_payload_prot;
  assign io_output_aw_payload_id = {cmdArbiter_io_chosen,cmdArbiter_io_output_payload_id};
  assign cmdArbiter_io_output_fork2_io_outputs_1_translated_valid = cmdArbiter_io_output_fork2_io_outputs_1_valid;
  assign cmdArbiter_io_output_fork2_io_outputs_1_translated_payload = cmdArbiter_io_chosen;
  assign cmdArbiter_io_output_fork2_io_outputs_1_translated_ready = cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_push_ready;
  assign io_output_w_valid = (cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_valid && _zz_io_output_w_valid);
  assign io_output_w_payload_data = _zz_io_output_w_payload_data;
  assign io_output_w_payload_strb = _zz_io_output_w_payload_strb;
  assign io_output_w_payload_last = _zz_io_output_w_payload_last;
  assign io_inputs_0_w_ready = ((cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_valid && io_output_w_ready) && (cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_payload == 1'b0));
  assign io_inputs_1_w_ready = ((cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_valid && io_output_w_ready) && (cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_payload == 1'b1));
  assign io_output_w_fire = (io_output_w_valid && io_output_w_ready);
  assign cmdArbiter_io_output_fork2_io_outputs_1_translated_fifo_io_pop_ready = (io_output_w_fire && io_output_w_payload_last);
  assign writeRspIndex = io_output_b_payload_id[3 : 3];
  assign writeRspSels_0 = (writeRspIndex == 1'b0);
  assign writeRspSels_1 = (writeRspIndex == 1'b1);
  assign io_inputs_0_b_valid = (io_output_b_valid && writeRspSels_0);
  assign io_inputs_0_b_payload_resp = io_output_b_payload_resp;
  assign io_inputs_0_b_payload_id = io_output_b_payload_id[2 : 0];
  assign io_inputs_1_b_valid = (io_output_b_valid && writeRspSels_1);
  assign io_inputs_1_b_payload_resp = io_output_b_payload_resp;
  assign io_inputs_1_b_payload_id = io_output_b_payload_id[2 : 0];
  assign io_output_b_ready = _zz_io_output_b_ready;

endmodule

module D2elAxiMerge_Axi4ReadOnlyArbiter (
  input  wire          io_inputs_0_ar_valid,
  output wire          io_inputs_0_ar_ready,
  input  wire [31:0]   io_inputs_0_ar_payload_addr,
  input  wire [2:0]    io_inputs_0_ar_payload_id,
  input  wire [7:0]    io_inputs_0_ar_payload_len,
  input  wire [2:0]    io_inputs_0_ar_payload_size,
  input  wire [1:0]    io_inputs_0_ar_payload_burst,
  input  wire [3:0]    io_inputs_0_ar_payload_cache,
  input  wire [2:0]    io_inputs_0_ar_payload_prot,
  output wire          io_inputs_0_r_valid,
  input  wire          io_inputs_0_r_ready,
  output wire [31:0]   io_inputs_0_r_payload_data,
  output wire [2:0]    io_inputs_0_r_payload_id,
  output wire [1:0]    io_inputs_0_r_payload_resp,
  output wire          io_inputs_0_r_payload_last,
  input  wire          io_inputs_1_ar_valid,
  output wire          io_inputs_1_ar_ready,
  input  wire [31:0]   io_inputs_1_ar_payload_addr,
  input  wire [2:0]    io_inputs_1_ar_payload_id,
  input  wire [7:0]    io_inputs_1_ar_payload_len,
  input  wire [2:0]    io_inputs_1_ar_payload_size,
  input  wire [1:0]    io_inputs_1_ar_payload_burst,
  input  wire [3:0]    io_inputs_1_ar_payload_cache,
  input  wire [2:0]    io_inputs_1_ar_payload_prot,
  output wire          io_inputs_1_r_valid,
  input  wire          io_inputs_1_r_ready,
  output wire [31:0]   io_inputs_1_r_payload_data,
  output wire [2:0]    io_inputs_1_r_payload_id,
  output wire [1:0]    io_inputs_1_r_payload_resp,
  output wire          io_inputs_1_r_payload_last,
  output wire          io_output_ar_valid,
  input  wire          io_output_ar_ready,
  output wire [31:0]   io_output_ar_payload_addr,
  output wire [3:0]    io_output_ar_payload_id,
  output wire [7:0]    io_output_ar_payload_len,
  output wire [2:0]    io_output_ar_payload_size,
  output wire [1:0]    io_output_ar_payload_burst,
  output wire [3:0]    io_output_ar_payload_cache,
  output wire [2:0]    io_output_ar_payload_prot,
  input  wire          io_output_r_valid,
  output wire          io_output_r_ready,
  input  wire [31:0]   io_output_r_payload_data,
  input  wire [3:0]    io_output_r_payload_id,
  input  wire [1:0]    io_output_r_payload_resp,
  input  wire          io_output_r_payload_last,
  input  wire          clk,
  input  wire          reset
);

  wire                cmdArbiter_io_inputs_0_ready;
  wire                cmdArbiter_io_inputs_1_ready;
  wire                cmdArbiter_io_output_valid;
  wire       [31:0]   cmdArbiter_io_output_payload_addr;
  wire       [2:0]    cmdArbiter_io_output_payload_id;
  wire       [7:0]    cmdArbiter_io_output_payload_len;
  wire       [2:0]    cmdArbiter_io_output_payload_size;
  wire       [1:0]    cmdArbiter_io_output_payload_burst;
  wire       [3:0]    cmdArbiter_io_output_payload_cache;
  wire       [2:0]    cmdArbiter_io_output_payload_prot;
  wire       [0:0]    cmdArbiter_io_chosen;
  wire       [1:0]    cmdArbiter_io_chosenOH;
  reg                 _zz_io_output_r_ready;
  wire       [0:0]    readRspIndex;
  wire                readRspSels_0;
  wire                readRspSels_1;

  D2elAxiMerge_StreamArbiter cmdArbiter (
    .io_inputs_0_valid         (io_inputs_0_ar_valid                   ), //i
    .io_inputs_0_ready         (cmdArbiter_io_inputs_0_ready           ), //o
    .io_inputs_0_payload_addr  (io_inputs_0_ar_payload_addr[31:0]      ), //i
    .io_inputs_0_payload_id    (io_inputs_0_ar_payload_id[2:0]         ), //i
    .io_inputs_0_payload_len   (io_inputs_0_ar_payload_len[7:0]        ), //i
    .io_inputs_0_payload_size  (io_inputs_0_ar_payload_size[2:0]       ), //i
    .io_inputs_0_payload_burst (io_inputs_0_ar_payload_burst[1:0]      ), //i
    .io_inputs_0_payload_cache (io_inputs_0_ar_payload_cache[3:0]      ), //i
    .io_inputs_0_payload_prot  (io_inputs_0_ar_payload_prot[2:0]       ), //i
    .io_inputs_1_valid         (io_inputs_1_ar_valid                   ), //i
    .io_inputs_1_ready         (cmdArbiter_io_inputs_1_ready           ), //o
    .io_inputs_1_payload_addr  (io_inputs_1_ar_payload_addr[31:0]      ), //i
    .io_inputs_1_payload_id    (io_inputs_1_ar_payload_id[2:0]         ), //i
    .io_inputs_1_payload_len   (io_inputs_1_ar_payload_len[7:0]        ), //i
    .io_inputs_1_payload_size  (io_inputs_1_ar_payload_size[2:0]       ), //i
    .io_inputs_1_payload_burst (io_inputs_1_ar_payload_burst[1:0]      ), //i
    .io_inputs_1_payload_cache (io_inputs_1_ar_payload_cache[3:0]      ), //i
    .io_inputs_1_payload_prot  (io_inputs_1_ar_payload_prot[2:0]       ), //i
    .io_output_valid           (cmdArbiter_io_output_valid             ), //o
    .io_output_ready           (io_output_ar_ready                     ), //i
    .io_output_payload_addr    (cmdArbiter_io_output_payload_addr[31:0]), //o
    .io_output_payload_id      (cmdArbiter_io_output_payload_id[2:0]   ), //o
    .io_output_payload_len     (cmdArbiter_io_output_payload_len[7:0]  ), //o
    .io_output_payload_size    (cmdArbiter_io_output_payload_size[2:0] ), //o
    .io_output_payload_burst   (cmdArbiter_io_output_payload_burst[1:0]), //o
    .io_output_payload_cache   (cmdArbiter_io_output_payload_cache[3:0]), //o
    .io_output_payload_prot    (cmdArbiter_io_output_payload_prot[2:0] ), //o
    .io_chosen                 (cmdArbiter_io_chosen                   ), //o
    .io_chosenOH               (cmdArbiter_io_chosenOH[1:0]            ), //o
    .clk                       (clk                                    ), //i
    .reset                     (reset                                  )  //i
  );
  always @(*) begin
    case(readRspIndex)
      1'b0 : _zz_io_output_r_ready = io_inputs_0_r_ready;
      default : _zz_io_output_r_ready = io_inputs_1_r_ready;
    endcase
  end

  assign io_inputs_0_ar_ready = cmdArbiter_io_inputs_0_ready;
  assign io_inputs_1_ar_ready = cmdArbiter_io_inputs_1_ready;
  assign io_output_ar_valid = cmdArbiter_io_output_valid;
  assign io_output_ar_payload_addr = cmdArbiter_io_output_payload_addr;
  assign io_output_ar_payload_len = cmdArbiter_io_output_payload_len;
  assign io_output_ar_payload_size = cmdArbiter_io_output_payload_size;
  assign io_output_ar_payload_burst = cmdArbiter_io_output_payload_burst;
  assign io_output_ar_payload_cache = cmdArbiter_io_output_payload_cache;
  assign io_output_ar_payload_prot = cmdArbiter_io_output_payload_prot;
  assign io_output_ar_payload_id = {cmdArbiter_io_chosen,cmdArbiter_io_output_payload_id};
  assign readRspIndex = io_output_r_payload_id[3 : 3];
  assign readRspSels_0 = (readRspIndex == 1'b0);
  assign readRspSels_1 = (readRspIndex == 1'b1);
  assign io_inputs_0_r_valid = (io_output_r_valid && readRspSels_0);
  assign io_inputs_0_r_payload_data = io_output_r_payload_data;
  assign io_inputs_0_r_payload_resp = io_output_r_payload_resp;
  assign io_inputs_0_r_payload_last = io_output_r_payload_last;
  assign io_inputs_0_r_payload_id = io_output_r_payload_id[2 : 0];
  assign io_inputs_1_r_valid = (io_output_r_valid && readRspSels_1);
  assign io_inputs_1_r_payload_data = io_output_r_payload_data;
  assign io_inputs_1_r_payload_resp = io_output_r_payload_resp;
  assign io_inputs_1_r_payload_last = io_output_r_payload_last;
  assign io_inputs_1_r_payload_id = io_output_r_payload_id[2 : 0];
  assign io_output_r_ready = _zz_io_output_r_ready;

endmodule

module D2elAxiMerge_StreamFifoLowLatency (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [0:0]    io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [0:0]    io_pop_payload,
  input  wire          io_flush,
  output wire [1:0]    io_occupancy,
  output wire [1:0]    io_availability,
  input  wire          clk,
  input  wire          reset
);

  wire                fifo_io_push_ready;
  wire                fifo_io_pop_valid;
  wire       [0:0]    fifo_io_pop_payload;
  wire       [1:0]    fifo_io_occupancy;
  wire       [1:0]    fifo_io_availability;

  D2elAxiMerge_StreamFifo fifo (
    .io_push_valid   (io_push_valid            ), //i
    .io_push_ready   (fifo_io_push_ready       ), //o
    .io_push_payload (io_push_payload          ), //i
    .io_pop_valid    (fifo_io_pop_valid        ), //o
    .io_pop_ready    (io_pop_ready             ), //i
    .io_pop_payload  (fifo_io_pop_payload      ), //o
    .io_flush        (io_flush                 ), //i
    .io_occupancy    (fifo_io_occupancy[1:0]   ), //o
    .io_availability (fifo_io_availability[1:0]), //o
    .clk             (clk                      ), //i
    .reset           (reset                    )  //i
  );
  assign io_push_ready = fifo_io_push_ready;
  assign io_pop_valid = fifo_io_pop_valid;
  assign io_pop_payload = fifo_io_pop_payload;
  assign io_occupancy = fifo_io_occupancy;
  assign io_availability = fifo_io_availability;

endmodule

module D2elAxiMerge_StreamFork (
  input  wire          io_input_valid,
  output reg           io_input_ready,
  input  wire [31:0]   io_input_payload_addr,
  input  wire [2:0]    io_input_payload_id,
  input  wire [7:0]    io_input_payload_len,
  input  wire [2:0]    io_input_payload_size,
  input  wire [1:0]    io_input_payload_burst,
  input  wire [3:0]    io_input_payload_cache,
  input  wire [2:0]    io_input_payload_prot,
  output wire          io_outputs_0_valid,
  input  wire          io_outputs_0_ready,
  output wire [31:0]   io_outputs_0_payload_addr,
  output wire [2:0]    io_outputs_0_payload_id,
  output wire [7:0]    io_outputs_0_payload_len,
  output wire [2:0]    io_outputs_0_payload_size,
  output wire [1:0]    io_outputs_0_payload_burst,
  output wire [3:0]    io_outputs_0_payload_cache,
  output wire [2:0]    io_outputs_0_payload_prot,
  output wire          io_outputs_1_valid,
  input  wire          io_outputs_1_ready,
  output wire [31:0]   io_outputs_1_payload_addr,
  output wire [2:0]    io_outputs_1_payload_id,
  output wire [7:0]    io_outputs_1_payload_len,
  output wire [2:0]    io_outputs_1_payload_size,
  output wire [1:0]    io_outputs_1_payload_burst,
  output wire [3:0]    io_outputs_1_payload_cache,
  output wire [2:0]    io_outputs_1_payload_prot,
  input  wire          clk,
  input  wire          reset
);

  reg                 logic_linkEnable_0;
  reg                 logic_linkEnable_1;
  wire                when_Stream_l1355;
  wire                when_Stream_l1355_1;
  wire                io_outputs_0_fire;
  wire                io_outputs_1_fire;

  always @(*) begin
    io_input_ready = 1'b1;
    if(when_Stream_l1355) begin
      io_input_ready = 1'b0;
    end
    if(when_Stream_l1355_1) begin
      io_input_ready = 1'b0;
    end
  end

  assign when_Stream_l1355 = ((! io_outputs_0_ready) && logic_linkEnable_0);
  assign when_Stream_l1355_1 = ((! io_outputs_1_ready) && logic_linkEnable_1);
  assign io_outputs_0_valid = (io_input_valid && logic_linkEnable_0);
  assign io_outputs_0_payload_addr = io_input_payload_addr;
  assign io_outputs_0_payload_id = io_input_payload_id;
  assign io_outputs_0_payload_len = io_input_payload_len;
  assign io_outputs_0_payload_size = io_input_payload_size;
  assign io_outputs_0_payload_burst = io_input_payload_burst;
  assign io_outputs_0_payload_cache = io_input_payload_cache;
  assign io_outputs_0_payload_prot = io_input_payload_prot;
  assign io_outputs_0_fire = (io_outputs_0_valid && io_outputs_0_ready);
  assign io_outputs_1_valid = (io_input_valid && logic_linkEnable_1);
  assign io_outputs_1_payload_addr = io_input_payload_addr;
  assign io_outputs_1_payload_id = io_input_payload_id;
  assign io_outputs_1_payload_len = io_input_payload_len;
  assign io_outputs_1_payload_size = io_input_payload_size;
  assign io_outputs_1_payload_burst = io_input_payload_burst;
  assign io_outputs_1_payload_cache = io_input_payload_cache;
  assign io_outputs_1_payload_prot = io_input_payload_prot;
  assign io_outputs_1_fire = (io_outputs_1_valid && io_outputs_1_ready);
  always @(posedge clk or posedge reset) begin
    if(reset) begin
      logic_linkEnable_0 <= 1'b1;
      logic_linkEnable_1 <= 1'b1;
    end else begin
      if(io_outputs_0_fire) begin
        logic_linkEnable_0 <= 1'b0;
      end
      if(io_outputs_1_fire) begin
        logic_linkEnable_1 <= 1'b0;
      end
      if(io_input_ready) begin
        logic_linkEnable_0 <= 1'b1;
        logic_linkEnable_1 <= 1'b1;
      end
    end
  end


endmodule

//D2elAxiMerge_StreamArbiter_1 replaced by D2elAxiMerge_StreamArbiter

module D2elAxiMerge_StreamArbiter (
  input  wire          io_inputs_0_valid,
  output wire          io_inputs_0_ready,
  input  wire [31:0]   io_inputs_0_payload_addr,
  input  wire [2:0]    io_inputs_0_payload_id,
  input  wire [7:0]    io_inputs_0_payload_len,
  input  wire [2:0]    io_inputs_0_payload_size,
  input  wire [1:0]    io_inputs_0_payload_burst,
  input  wire [3:0]    io_inputs_0_payload_cache,
  input  wire [2:0]    io_inputs_0_payload_prot,
  input  wire          io_inputs_1_valid,
  output wire          io_inputs_1_ready,
  input  wire [31:0]   io_inputs_1_payload_addr,
  input  wire [2:0]    io_inputs_1_payload_id,
  input  wire [7:0]    io_inputs_1_payload_len,
  input  wire [2:0]    io_inputs_1_payload_size,
  input  wire [1:0]    io_inputs_1_payload_burst,
  input  wire [3:0]    io_inputs_1_payload_cache,
  input  wire [2:0]    io_inputs_1_payload_prot,
  output wire          io_output_valid,
  input  wire          io_output_ready,
  output wire [31:0]   io_output_payload_addr,
  output wire [2:0]    io_output_payload_id,
  output wire [7:0]    io_output_payload_len,
  output wire [2:0]    io_output_payload_size,
  output wire [1:0]    io_output_payload_burst,
  output wire [3:0]    io_output_payload_cache,
  output wire [2:0]    io_output_payload_prot,
  output wire [0:0]    io_chosen,
  output wire [1:0]    io_chosenOH,
  input  wire          clk,
  input  wire          reset
);

  wire       [3:0]    _zz__zz_maskProposal_0_2;
  wire       [3:0]    _zz__zz_maskProposal_0_2_1;
  wire       [1:0]    _zz__zz_maskProposal_0_2_2;
  reg                 locked;
  wire                maskProposal_0;
  wire                maskProposal_1;
  reg                 maskLocked_0;
  reg                 maskLocked_1;
  wire                maskRouted_0;
  wire                maskRouted_1;
  wire       [1:0]    _zz_maskProposal_0;
  wire       [3:0]    _zz_maskProposal_0_1;
  wire       [3:0]    _zz_maskProposal_0_2;
  wire       [1:0]    _zz_maskProposal_0_3;
  wire                io_output_fire;
  wire                _zz_io_chosen;

  assign _zz__zz_maskProposal_0_2 = (_zz_maskProposal_0_1 - _zz__zz_maskProposal_0_2_1);
  assign _zz__zz_maskProposal_0_2_2 = {maskLocked_0,maskLocked_1};
  assign _zz__zz_maskProposal_0_2_1 = {2'd0, _zz__zz_maskProposal_0_2_2};
  assign maskRouted_0 = (locked ? maskLocked_0 : maskProposal_0);
  assign maskRouted_1 = (locked ? maskLocked_1 : maskProposal_1);
  assign _zz_maskProposal_0 = {io_inputs_1_valid,io_inputs_0_valid};
  assign _zz_maskProposal_0_1 = {_zz_maskProposal_0,_zz_maskProposal_0};
  assign _zz_maskProposal_0_2 = (_zz_maskProposal_0_1 & (~ _zz__zz_maskProposal_0_2));
  assign _zz_maskProposal_0_3 = (_zz_maskProposal_0_2[3 : 2] | _zz_maskProposal_0_2[1 : 0]);
  assign maskProposal_0 = _zz_maskProposal_0_3[0];
  assign maskProposal_1 = _zz_maskProposal_0_3[1];
  assign io_output_fire = (io_output_valid && io_output_ready);
  assign io_output_valid = ((io_inputs_0_valid && maskRouted_0) || (io_inputs_1_valid && maskRouted_1));
  assign io_output_payload_addr = (maskRouted_0 ? io_inputs_0_payload_addr : io_inputs_1_payload_addr);
  assign io_output_payload_id = (maskRouted_0 ? io_inputs_0_payload_id : io_inputs_1_payload_id);
  assign io_output_payload_len = (maskRouted_0 ? io_inputs_0_payload_len : io_inputs_1_payload_len);
  assign io_output_payload_size = (maskRouted_0 ? io_inputs_0_payload_size : io_inputs_1_payload_size);
  assign io_output_payload_burst = (maskRouted_0 ? io_inputs_0_payload_burst : io_inputs_1_payload_burst);
  assign io_output_payload_cache = (maskRouted_0 ? io_inputs_0_payload_cache : io_inputs_1_payload_cache);
  assign io_output_payload_prot = (maskRouted_0 ? io_inputs_0_payload_prot : io_inputs_1_payload_prot);
  assign io_inputs_0_ready = (maskRouted_0 && io_output_ready);
  assign io_inputs_1_ready = (maskRouted_1 && io_output_ready);
  assign io_chosenOH = {maskRouted_1,maskRouted_0};
  assign _zz_io_chosen = io_chosenOH[1];
  assign io_chosen = _zz_io_chosen;
  always @(posedge clk or posedge reset) begin
    if(reset) begin
      locked <= 1'b0;
      maskLocked_0 <= 1'b0;
      maskLocked_1 <= 1'b1;
    end else begin
      if(io_output_valid) begin
        maskLocked_0 <= maskRouted_0;
        maskLocked_1 <= maskRouted_1;
      end
      if(io_output_valid) begin
        locked <= 1'b1;
      end
      if(io_output_fire) begin
        locked <= 1'b0;
      end
    end
  end


endmodule

module D2elAxiMerge_StreamFifo (
  input  wire          io_push_valid,
  output wire          io_push_ready,
  input  wire [0:0]    io_push_payload,
  output wire          io_pop_valid,
  input  wire          io_pop_ready,
  output wire [0:0]    io_pop_payload,
  input  wire          io_flush,
  output wire [1:0]    io_occupancy,
  output wire [1:0]    io_availability,
  input  wire          clk,
  input  wire          reset
);

  wire       [0:0]    logic_ram_spinal_port1;
  wire       [0:0]    _zz_logic_ram_port;
  reg                 _zz_1;
  wire                logic_ptr_doPush;
  wire                logic_ptr_doPop;
  wire                logic_ptr_full;
  wire                logic_ptr_empty;
  reg        [1:0]    logic_ptr_push;
  reg        [1:0]    logic_ptr_pop;
  wire       [1:0]    logic_ptr_occupancy;
  wire       [1:0]    logic_ptr_popOnIo;
  wire                when_Stream_l1557;
  reg                 logic_ptr_wentUp;
  wire                io_push_fire;
  wire                logic_push_onRam_write_valid;
  wire       [0:0]    logic_push_onRam_write_payload_address;
  wire       [0:0]    logic_push_onRam_write_payload_data;
  wire                logic_pop_addressGen_valid;
  wire                logic_pop_addressGen_ready;
  wire       [0:0]    logic_pop_addressGen_payload;
  wire                logic_pop_addressGen_fire;
  wire       [0:0]    logic_pop_async_readed;
  wire                logic_pop_addressGen_translated_valid;
  wire                logic_pop_addressGen_translated_ready;
  wire       [0:0]    logic_pop_addressGen_translated_payload;
  (* ram_style = "distributed" *) reg [0:0] logic_ram [0:1];

  assign _zz_logic_ram_port = logic_push_onRam_write_payload_data;
  always @(posedge clk) begin
    if(_zz_1) begin
      logic_ram[logic_push_onRam_write_payload_address] <= _zz_logic_ram_port;
    end
  end

  assign logic_ram_spinal_port1 = logic_ram[logic_pop_addressGen_payload];
  always @(*) begin
    _zz_1 = 1'b0;
    if(logic_push_onRam_write_valid) begin
      _zz_1 = 1'b1;
    end
  end

  assign when_Stream_l1557 = (logic_ptr_doPush != logic_ptr_doPop);
  assign logic_ptr_full = (((logic_ptr_push ^ logic_ptr_popOnIo) ^ 2'b10) == 2'b00);
  assign logic_ptr_empty = (logic_ptr_push == logic_ptr_pop);
  assign logic_ptr_occupancy = (logic_ptr_push - logic_ptr_popOnIo);
  assign io_push_ready = (! logic_ptr_full);
  assign io_push_fire = (io_push_valid && io_push_ready);
  assign logic_ptr_doPush = io_push_fire;
  assign logic_push_onRam_write_valid = io_push_fire;
  assign logic_push_onRam_write_payload_address = logic_ptr_push[0:0];
  assign logic_push_onRam_write_payload_data = io_push_payload;
  assign logic_pop_addressGen_valid = (! logic_ptr_empty);
  assign logic_pop_addressGen_payload = logic_ptr_pop[0:0];
  assign logic_pop_addressGen_fire = (logic_pop_addressGen_valid && logic_pop_addressGen_ready);
  assign logic_ptr_doPop = logic_pop_addressGen_fire;
  assign logic_pop_async_readed = logic_ram_spinal_port1;
  assign logic_pop_addressGen_translated_valid = logic_pop_addressGen_valid;
  assign logic_pop_addressGen_ready = logic_pop_addressGen_translated_ready;
  assign logic_pop_addressGen_translated_payload = logic_pop_async_readed;
  assign io_pop_valid = logic_pop_addressGen_translated_valid;
  assign logic_pop_addressGen_translated_ready = io_pop_ready;
  assign io_pop_payload = logic_pop_addressGen_translated_payload;
  assign logic_ptr_popOnIo = logic_ptr_pop;
  assign io_occupancy = logic_ptr_occupancy;
  assign io_availability = (2'b10 - logic_ptr_occupancy);
  always @(posedge clk or posedge reset) begin
    if(reset) begin
      logic_ptr_push <= 2'b00;
      logic_ptr_pop <= 2'b00;
      logic_ptr_wentUp <= 1'b0;
    end else begin
      if(when_Stream_l1557) begin
        logic_ptr_wentUp <= logic_ptr_doPush;
      end
      if(io_flush) begin
        logic_ptr_wentUp <= 1'b0;
      end
      if(logic_ptr_doPush) begin
        logic_ptr_push <= (logic_ptr_push + 2'b01);
      end
      if(logic_ptr_doPop) begin
        logic_ptr_pop <= (logic_ptr_pop + 2'b01);
      end
      if(io_flush) begin
        logic_ptr_push <= 2'b00;
        logic_ptr_pop <= 2'b00;
      end
    end
  end


endmodule
