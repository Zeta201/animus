// Tiles M N and K across tile_feeder and pe_array, loading activation and weight tiles from arbitrated banked SRAM through a double buffer so the next tile loads while the current tile executes, and writes results to output SRAM.
module gemm_controller #(
    parameter ARRAY_ROWS    = 4,
    parameter ARRAY_COLS    = 4,
    parameter ACT_WIDTH     = 8,
    parameter WGT_WIDTH     = 8,
    parameter ACC_WIDTH     = 32,
    parameter K_MAX         = 16,
    parameter MAX_M         = 16,
    parameter MAX_N         = 16,
    parameter MAX_K         = 32,
    parameter DIM_BITS      = 16,
    parameter NUM_BANKS     = 4,
    parameter WR_FIFO_DEPTH = 4
) (
    input  wire                        clk,
    input  wire                        rst_n,

    input  wire                        start,
    input  wire [DIM_BITS-1:0]         matrix_m,
    input  wire [DIM_BITS-1:0]         matrix_n,
    input  wire [DIM_BITS-1:0]         matrix_k,

    input  wire                        a_wr_en,
    input  wire [$clog2(MAX_M)-1:0]    a_wr_row,
    input  wire [$clog2(MAX_K)-1:0]    a_wr_k,
    input  wire signed [ACT_WIDTH-1:0] a_wr_data,

    input  wire                        b_wr_en,
    input  wire [$clog2(MAX_K)-1:0]    b_wr_k,
    input  wire [$clog2(MAX_N)-1:0]    b_wr_col,
    input  wire signed [WGT_WIDTH-1:0] b_wr_data,

    output reg                         busy,
    output reg                         done,
    output reg                         error,
    output reg  [2:0]                  error_code,

    input  wire [$clog2(MAX_M)-1:0]    c_rd_row,
    input  wire [$clog2(MAX_N)-1:0]    c_rd_col,
    input  wire                        c_rd_en,
    output wire signed [ACC_WIDTH-1:0] c_rd_data,
    output wire                        c_rd_valid,

    // second requester into the same banked memory the native a_wr and loader paths use, flat addressed with the same row times MAX_K plus k linear encoding as a_wr_addr_lin, originally added for arbitration testing only but this is also the real port a DMA channel loads activations through once wired up, so it can genuinely stall a writer that does not retry
    input  wire                        ext_act_req_en,
    input  wire                        ext_act_req_we,
    input  wire [$clog2(MAX_M*MAX_K)-1:0] ext_act_req_addr,
    input  wire signed [ACT_WIDTH-1:0] ext_act_req_wr_data,
    output wire signed [ACT_WIDTH-1:0] ext_act_rd_data,
    output wire                        ext_act_rd_valid,
    output wire                        ext_act_stall,

    input  wire                        ext_wgt_req_en,
    input  wire                        ext_wgt_req_we,
    input  wire [$clog2(MAX_K*MAX_N)-1:0] ext_wgt_req_addr,
    input  wire signed [WGT_WIDTH-1:0] ext_wgt_req_wr_data,
    output wire signed [WGT_WIDTH-1:0] ext_wgt_rd_data,
    output wire                        ext_wgt_rd_valid,
    output wire                        ext_wgt_stall
);

    localparam K_BITS = $clog2(K_MAX + 1);
    localparam FEEDER_ROW_BITS = (ARRAY_ROWS > 1) ? $clog2(ARRAY_ROWS) : 1;
    localparam FEEDER_COL_BITS = (ARRAY_COLS > 1) ? $clog2(ARRAY_COLS) : 1;

    localparam ACT_TOTAL = MAX_M * MAX_K;
    localparam WGT_TOTAL = MAX_K * MAX_N;
    localparam OUT_ADDR_WIDTH = $clog2(MAX_M * MAX_N);

    localparam ACT_BANK_SEL_BITS = (NUM_BANKS > 1) ? $clog2(NUM_BANKS) : 1;
    localparam WGT_BANK_SEL_BITS = (NUM_BANKS > 1) ? $clog2(NUM_BANKS) : 1;
    localparam ACT_BANK_DEPTH    = ACT_TOTAL / NUM_BANKS;
    localparam WGT_BANK_DEPTH    = WGT_TOTAL / NUM_BANKS;
    localparam ACT_LOCAL_BITS    = (ACT_BANK_DEPTH > 1) ? $clog2(ACT_BANK_DEPTH) : 1;
    localparam WGT_LOCAL_BITS    = (WGT_BANK_DEPTH > 1) ? $clog2(WGT_BANK_DEPTH) : 1;
    localparam ACT_ADDR_WIDTH    = ACT_BANK_SEL_BITS + ACT_LOCAL_BITS;
    localparam WGT_ADDR_WIDTH    = WGT_BANK_SEL_BITS + WGT_LOCAL_BITS;

    localparam ACT_DB_DEPTH  = ARRAY_ROWS * K_MAX;
    localparam WGT_DB_DEPTH  = ARRAY_COLS * K_MAX;
    localparam ACT_DB_ADDR_W = (ACT_DB_DEPTH > 1) ? $clog2(ACT_DB_DEPTH) : 1;
    localparam WGT_DB_ADDR_W = (WGT_DB_DEPTH > 1) ? $clog2(WGT_DB_DEPTH) : 1;

    localparam ERR_NONE            = 3'd0;
    localparam ERR_ZERO_DIM        = 3'd1;
    localparam ERR_DIM_TOO_LARGE   = 3'd2;
    localparam ERR_FEEDER          = 3'd3;
    localparam ERR_WRFIFO_OVERFLOW = 3'd4;

    localparam ST_IDLE           = 4'd0;
    localparam ST_VALIDATE       = 4'd1;
    localparam ST_INIT_TILE      = 4'd2;
    localparam ST_CLEAR_ACC      = 4'd3;
    localparam ST_NEED_SWAP      = 4'd4;
    localparam ST_SWAP_WAIT      = 4'd5;
    localparam ST_COPY_TO_FEEDER = 4'd6;
    localparam ST_START_FEEDER   = 4'd7;
    localparam ST_WAIT_FEEDER    = 4'd8;
    localparam ST_ADVANCE_K      = 4'd9;
    localparam ST_COLLECT_OUT    = 4'd10;
    localparam ST_ADVANCE_TILE   = 4'd11;
    localparam ST_COMPLETE       = 4'd12;
    localparam ST_ERR            = 4'd13;

    generate
        if (K_MAX < 1) begin : PARAM_CHECK_K_MAX
            gemm_controller_requires_K_MAX_to_be_at_least_1 violation();
        end
        if (ARRAY_ROWS < 1) begin : PARAM_CHECK_ROWS
            gemm_controller_requires_ARRAY_ROWS_to_be_at_least_1 violation();
        end
        if (ARRAY_COLS < 1) begin : PARAM_CHECK_COLS
            gemm_controller_requires_ARRAY_COLS_to_be_at_least_1 violation();
        end
        if (NUM_BANKS < 1) begin : PARAM_CHECK_NUM_BANKS
            gemm_controller_requires_NUM_BANKS_to_be_at_least_1 violation();
        end
        if ((ACT_TOTAL % NUM_BANKS) != 0) begin : PARAM_CHECK_ACT_BANK_DIVISION
            gemm_controller_requires_NUM_BANKS_to_evenly_divide_MAX_M_times_MAX_K violation();
        end
        if ((WGT_TOTAL % NUM_BANKS) != 0) begin : PARAM_CHECK_WGT_BANK_DIVISION
            gemm_controller_requires_NUM_BANKS_to_evenly_divide_MAX_K_times_MAX_N violation();
        end
    endgenerate

    localparam NEXT_TILE_W = 1 + 3 * DIM_BITS;

    function automatic [NEXT_TILE_W-1:0] f_next_tile;
        input [DIM_BITS-1:0] cur_m;
        input [DIM_BITS-1:0] cur_n;
        input [DIM_BITS-1:0] cur_k;
        input [DIM_BITS-1:0] mt;
        input [DIM_BITS-1:0] nt;
        input [DIM_BITS-1:0] kt;
        begin
            if (cur_k < kt - 1'b1)
                f_next_tile = {1'b1, cur_m, cur_n, cur_k + 1'b1};
            else if (cur_n < nt - 1'b1)
                f_next_tile = {1'b1, cur_m, cur_n + 1'b1, {DIM_BITS{1'b0}}};
            else if (cur_m < mt - 1'b1)
                f_next_tile = {1'b1, cur_m + 1'b1, {DIM_BITS{1'b0}}, {DIM_BITS{1'b0}}};
            else
                f_next_tile = {1'b0, {DIM_BITS{1'b0}}, {DIM_BITS{1'b0}}, {DIM_BITS{1'b0}}};
        end
    endfunction

    function automatic [DIM_BITS-1:0] f_tile_base;
        input [DIM_BITS-1:0] idx;
        input [DIM_BITS-1:0] tile_size;
        begin
            f_tile_base = idx * tile_size;
        end
    endfunction

    function automatic [DIM_BITS-1:0] f_tile_len;
        input [DIM_BITS-1:0] idx;
        input [DIM_BITS-1:0] total;
        input [DIM_BITS-1:0] tile_size;
        reg [DIM_BITS-1:0] base;
        reg [DIM_BITS-1:0] rem;
        begin
            base = idx * tile_size;
            rem  = total - base;
            f_tile_len = (rem < tile_size) ? rem : tile_size;
        end
    endfunction

    wire a_wr_valid = a_wr_en && !busy && (a_wr_row < MAX_M) && (a_wr_k < MAX_K);
    wire b_wr_valid = b_wr_en && !busy && (b_wr_k < MAX_K) && (b_wr_col < MAX_N);
    wire [ACT_ADDR_WIDTH-1:0] a_wr_addr_lin = a_wr_row * MAX_K + a_wr_k;
    wire [WGT_ADDR_WIDTH-1:0] b_wr_addr_lin = b_wr_k * MAX_N + b_wr_col;

    // forward declared since the loader and write drain processes below assign these but the port 0 mux above needs them
    reg ld_act_bank_en;
    reg [ACT_ADDR_WIDTH-1:0] ld_act_bank_addr;
    reg ld_wgt_bank_en;
    reg [WGT_ADDR_WIDTH-1:0] ld_wgt_bank_addr;
    reg act_wr_issuing_prev, wgt_wr_issuing_prev;

    // port 0 is shared by the host write path and the loader's read path since writes only happen while idle and the loader only runs while busy, port 1 is exposed externally for synthetic arbitration testing

    wire                       act_p0_en, act_p0_we;
    wire [ACT_ADDR_WIDTH-1:0]  act_p0_addr;
    wire signed [ACT_WIDTH-1:0] act_p0_wr_data;
    wire signed [ACT_WIDTH-1:0] act_p0_rd_data;
    wire                       act_p0_rd_valid, act_p0_stall;
    wire                       act_bank_error;

    banked_memory #(
        .DATA_WIDTH (ACT_WIDTH),
        .NUM_BANKS  (NUM_BANKS),
        .BANK_DEPTH (ACT_BANK_DEPTH)
    ) u_act_bank (
        .clk        (clk),
        .rst_n      (rst_n),
        .p0_en      (act_p0_en),
        .p0_we      (act_p0_we),
        .p0_addr    (act_p0_addr),
        .p0_wr_data (act_p0_wr_data),
        .p0_rd_data (act_p0_rd_data),
        .p0_rd_valid(act_p0_rd_valid),
        .p0_stall   (act_p0_stall),
        .p1_en      (ext_act_req_en),
        .p1_we      (ext_act_req_we),
        .p1_addr    (ext_act_req_addr[ACT_ADDR_WIDTH-1:0]),
        .p1_wr_data (ext_act_req_wr_data),
        .p1_rd_data (ext_act_rd_data),
        .p1_rd_valid(ext_act_rd_valid),
        .p1_stall   (ext_act_stall),
        .error      (act_bank_error)
    );

    wire                       wgt_p0_en, wgt_p0_we;
    wire [WGT_ADDR_WIDTH-1:0]  wgt_p0_addr;
    wire signed [WGT_WIDTH-1:0] wgt_p0_wr_data;
    wire signed [WGT_WIDTH-1:0] wgt_p0_rd_data;
    wire                       wgt_p0_rd_valid, wgt_p0_stall;
    wire                       wgt_bank_error;

    banked_memory #(
        .DATA_WIDTH (WGT_WIDTH),
        .NUM_BANKS  (NUM_BANKS),
        .BANK_DEPTH (WGT_BANK_DEPTH)
    ) u_wgt_bank (
        .clk        (clk),
        .rst_n      (rst_n),
        .p0_en      (wgt_p0_en),
        .p0_we      (wgt_p0_we),
        .p0_addr    (wgt_p0_addr),
        .p0_wr_data (wgt_p0_wr_data),
        .p0_rd_data (wgt_p0_rd_data),
        .p0_rd_valid(wgt_p0_rd_valid),
        .p0_stall   (wgt_p0_stall),
        .p1_en      (ext_wgt_req_en),
        .p1_we      (ext_wgt_req_we),
        .p1_addr    (ext_wgt_req_addr[WGT_ADDR_WIDTH-1:0]),
        .p1_wr_data (ext_wgt_req_wr_data),
        .p1_rd_data (ext_wgt_rd_data),
        .p1_rd_valid(ext_wgt_rd_valid),
        .p1_stall   (ext_wgt_stall),
        .error      (wgt_bank_error)
    );

    // a write pulse is queued here and drained into port 0 with retry against bank stalls so a conflict with the synthetic second requester never drops a write

    wire act_wr_success = act_wr_issuing_prev && !act_p0_stall;
    wire wgt_wr_success = wgt_wr_issuing_prev && !wgt_p0_stall;

    wire act_wrfifo_wr_ready, act_wrfifo_rd_valid;
    wire [ACT_ADDR_WIDTH+ACT_WIDTH-1:0] act_wrfifo_rd_data;

    request_fifo #(
        .DATA_WIDTH (ACT_ADDR_WIDTH + ACT_WIDTH),
        .DEPTH      (WR_FIFO_DEPTH)
    ) u_act_wrfifo (
        .clk      (clk),
        .rst_n    (rst_n),
        .wr_valid (a_wr_valid),
        .wr_data  ({a_wr_addr_lin, a_wr_data}),
        .wr_ready (act_wrfifo_wr_ready),
        .rd_valid (act_wrfifo_rd_valid),
        .rd_data  (act_wrfifo_rd_data),
        .rd_ready (act_wr_success),
        .full     (),
        .empty    (),
        .count    ()
    );

    wire wgt_wrfifo_wr_ready, wgt_wrfifo_rd_valid;
    wire [WGT_ADDR_WIDTH+WGT_WIDTH-1:0] wgt_wrfifo_rd_data;

    request_fifo #(
        .DATA_WIDTH (WGT_ADDR_WIDTH + WGT_WIDTH),
        .DEPTH      (WR_FIFO_DEPTH)
    ) u_wgt_wrfifo (
        .clk      (clk),
        .rst_n    (rst_n),
        .wr_valid (b_wr_valid),
        .wr_data  ({b_wr_addr_lin, b_wr_data}),
        .wr_ready (wgt_wrfifo_wr_ready),
        .rd_valid (wgt_wrfifo_rd_valid),
        .rd_data  (wgt_wrfifo_rd_data),
        .rd_ready (wgt_wr_success),
        .full     (),
        .empty    (),
        .count    ()
    );

    // the write drain always wins port 0 over the loader, a pending host write can still be draining in the cycle busy first goes high and a loader request that loses this round just retries like any other stall
    wire act_wr_issue = act_wrfifo_rd_valid;
    wire wgt_wr_issue = wgt_wrfifo_rd_valid;

    assign act_p0_en      = act_wr_issue ? 1'b1 : ld_act_bank_en;
    assign act_p0_we      = act_wr_issue;
    assign act_p0_addr    = act_wr_issue ? act_wrfifo_rd_data[ACT_ADDR_WIDTH+ACT_WIDTH-1:ACT_WIDTH] : ld_act_bank_addr;
    assign act_p0_wr_data = act_wr_issue ? act_wrfifo_rd_data[ACT_WIDTH-1:0] : {ACT_WIDTH{1'b0}};

    assign wgt_p0_en      = wgt_wr_issue ? 1'b1 : ld_wgt_bank_en;
    assign wgt_p0_we      = wgt_wr_issue;
    assign wgt_p0_addr    = wgt_wr_issue ? wgt_wrfifo_rd_data[WGT_ADDR_WIDTH+WGT_WIDTH-1:WGT_WIDTH] : ld_wgt_bank_addr;
    assign wgt_p0_wr_data = wgt_wr_issue ? wgt_wrfifo_rd_data[WGT_WIDTH-1:0] : {WGT_WIDTH{1'b0}};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            act_wr_issuing_prev <= 1'b0;
            wgt_wr_issuing_prev <= 1'b0;
        end else begin
            act_wr_issuing_prev <= act_wr_issue;
            wgt_wr_issuing_prev <= wgt_wr_issue;
        end
    end

    wire act_wrfifo_overflow = a_wr_valid && !act_wrfifo_wr_ready;
    wire wgt_wrfifo_overflow = b_wr_valid && !wgt_wrfifo_wr_ready;

    reg                        out_sram_wr_en;
    reg  [OUT_ADDR_WIDTH-1:0]  out_sram_wr_addr;
    reg  signed [ACC_WIDTH-1:0] out_sram_wr_data;
    wire [OUT_ADDR_WIDTH-1:0]  out_sram_rd_addr_lin = c_rd_row * MAX_N + c_rd_col;
    wire                       out_sram_error;

    output_sram #(
        .DATA_WIDTH (ACC_WIDTH),
        .ADDR_WIDTH (OUT_ADDR_WIDTH),
        .DEPTH      (MAX_M * MAX_N)
    ) u_out_sram (
        .clk      (clk),
        .rst_n    (rst_n),
        .wr_en    (out_sram_wr_en),
        .wr_addr  (out_sram_wr_addr),
        .wr_data  (out_sram_wr_data),
        .rd_en    (c_rd_en),
        .rd_addr  (out_sram_rd_addr_lin),
        .rd_data  (c_rd_data),
        .rd_valid (c_rd_valid),
        .error    (out_sram_error)
    );

    // the loader fills the inactive side while the active side is copied into tile_feeder for the array to consume, so the next tile loads while the current one computes

    reg                        act_db_wr_en;
    reg  [ACT_DB_ADDR_W-1:0]   act_db_wr_addr;
    reg  signed [ACT_WIDTH-1:0] act_db_wr_data;
    reg                        act_db_rd_en;
    reg  [ACT_DB_ADDR_W-1:0]   act_db_rd_addr;
    wire signed [ACT_WIDTH-1:0] act_db_rd_data;
    wire                       act_db_rd_valid;
    reg                        act_db_swap_req;
    wire                       act_db_swap_done, act_db_swap_busy, act_db_active_sel, act_db_error;

    double_buffer #(
        .DATA_WIDTH (ACT_WIDTH),
        .ADDR_WIDTH (ACT_DB_ADDR_W),
        .DEPTH      (ACT_DB_DEPTH)
    ) u_act_db (
        .clk        (clk),
        .rst_n      (rst_n),
        .wr_en      (act_db_wr_en),
        .wr_addr    (act_db_wr_addr),
        .wr_data    (act_db_wr_data),
        .rd_en      (act_db_rd_en),
        .rd_addr    (act_db_rd_addr),
        .rd_data    (act_db_rd_data),
        .rd_valid   (act_db_rd_valid),
        .swap_req   (act_db_swap_req),
        .swap_done  (act_db_swap_done),
        .swap_busy  (act_db_swap_busy),
        .active_sel (act_db_active_sel),
        .error      (act_db_error)
    );

    reg                        wgt_db_wr_en;
    reg  [WGT_DB_ADDR_W-1:0]   wgt_db_wr_addr;
    reg  signed [WGT_WIDTH-1:0] wgt_db_wr_data;
    reg                        wgt_db_rd_en;
    reg  [WGT_DB_ADDR_W-1:0]   wgt_db_rd_addr;
    wire signed [WGT_WIDTH-1:0] wgt_db_rd_data;
    wire                       wgt_db_rd_valid;
    reg                        wgt_db_swap_req;
    wire                       wgt_db_swap_done, wgt_db_swap_busy, wgt_db_active_sel, wgt_db_error;

    double_buffer #(
        .DATA_WIDTH (WGT_WIDTH),
        .ADDR_WIDTH (WGT_DB_ADDR_W),
        .DEPTH      (WGT_DB_DEPTH)
    ) u_wgt_db (
        .clk        (clk),
        .rst_n      (rst_n),
        .wr_en      (wgt_db_wr_en),
        .wr_addr    (wgt_db_wr_addr),
        .wr_data    (wgt_db_wr_data),
        .rd_en      (wgt_db_rd_en),
        .rd_addr    (wgt_db_rd_addr),
        .rd_data    (wgt_db_rd_data),
        .rd_valid   (wgt_db_rd_valid),
        .swap_req   (wgt_db_swap_req),
        .swap_done  (wgt_db_swap_done),
        .swap_busy  (wgt_db_swap_busy),
        .active_sel (wgt_db_active_sel),
        .error      (wgt_db_error)
    );

    reg                         feeder_act_wr_en;
    reg [FEEDER_ROW_BITS-1:0]   feeder_act_wr_row;
    reg [K_BITS-1:0]            feeder_act_wr_k;
    reg signed [ACT_WIDTH-1:0]  feeder_act_wr_data;
    reg                         feeder_wgt_wr_en;
    reg [FEEDER_COL_BITS-1:0]   feeder_wgt_wr_col;
    reg [K_BITS-1:0]            feeder_wgt_wr_k;
    reg signed [WGT_WIDTH-1:0]  feeder_wgt_wr_data;
    reg                         feeder_start;
    reg [K_BITS-1:0]            feeder_k_len;
    wire                        feeder_busy, feeder_done, feeder_error;
    wire                        feeder_valid_out;
    wire signed [ARRAY_ROWS*ACT_WIDTH-1:0] feeder_act_out_flat;
    wire signed [ARRAY_COLS*WGT_WIDTH-1:0] feeder_wgt_out_flat;

    tile_feeder #(
        .ARRAY_ROWS (ARRAY_ROWS),
        .ARRAY_COLS (ARRAY_COLS),
        .ACT_WIDTH  (ACT_WIDTH),
        .WGT_WIDTH  (WGT_WIDTH),
        .K_MAX      (K_MAX)
    ) u_feeder (
        .clk          (clk),
        .rst_n        (rst_n),
        .act_wr_en    (feeder_act_wr_en),
        .act_wr_row   (feeder_act_wr_row),
        .act_wr_k     (feeder_act_wr_k),
        .act_wr_data  (feeder_act_wr_data),
        .wgt_wr_en    (feeder_wgt_wr_en),
        .wgt_wr_col   (feeder_wgt_wr_col),
        .wgt_wr_k     (feeder_wgt_wr_k),
        .wgt_wr_data  (feeder_wgt_wr_data),
        .start        (feeder_start),
        .k_len        (feeder_k_len),
        .busy         (feeder_busy),
        .done         (feeder_done),
        .error        (feeder_error),
        .valid_out    (feeder_valid_out),
        .act_out_flat (feeder_act_out_flat),
        .wgt_out_flat (feeder_wgt_out_flat)
    );

    reg array_acc_clear;
    wire signed [ARRAY_ROWS*ARRAY_COLS*ACC_WIDTH-1:0] array_acc_out_flat;

    pe_array #(
        .ARRAY_ROWS (ARRAY_ROWS),
        .ARRAY_COLS (ARRAY_COLS),
        .ACT_WIDTH  (ACT_WIDTH),
        .WGT_WIDTH  (WGT_WIDTH),
        .ACC_WIDTH  (ACC_WIDTH)
    ) u_array (
        .clk          (clk),
        .rst_n        (rst_n),
        .acc_clear    (array_acc_clear),
        .valid_in     (feeder_valid_out),
        .act_in_flat  (feeder_act_out_flat),
        .wgt_in_flat  (feeder_wgt_out_flat),
        .acc_out_flat (array_acc_out_flat)
    );

    reg [3:0] state;
    reg [DIM_BITS-1:0] m_r, n_r, k_r;
    reg [DIM_BITS-1:0] m_tiles, n_tiles, k_tiles;
    reg [DIM_BITS-1:0] m_tile_idx, n_tile_idx, k_tile_idx;
    reg [DIM_BITS-1:0] m0, n0, k0;
    reg [DIM_BITS-1:0] rows_this_tile, cols_this_tile;
    reg [K_BITS-1:0]   k_len_this;

    reg [DIM_BITS-1:0] act_row_cnt, act_k_cnt;
    reg [DIM_BITS-1:0] wgt_col_cnt, wgt_k_cnt;
    reg act_issue_done, act_waiting;
    reg wgt_issue_done, wgt_waiting;
    reg [DIM_BITS-1:0] collect_row_cnt, collect_col_cnt;

    reg act_swap_seen, wgt_swap_seen;

    // the tile the loader is currently fetching into the inactive side, always one tile ahead of the tile compute is working on
    reg ld_valid;
    reg [DIM_BITS-1:0] ld_m0, ld_n0, ld_k0;
    reg [DIM_BITS-1:0] ld_rows, ld_cols;
    reg [K_BITS-1:0]   ld_klen;

    reg ld_act_waiting;
    reg [DIM_BITS-1:0] ld_act_row_cnt, ld_act_k_cnt;
    reg ld_act_issue_done;

    reg ld_wgt_waiting;
    reg [DIM_BITS-1:0] ld_wgt_col_cnt, ld_wgt_k_cnt;
    reg ld_wgt_issue_done;

    wire [NEXT_TILE_W-1:0] next_tile = f_next_tile(m_tile_idx, n_tile_idx, k_tile_idx, m_tiles, n_tiles, k_tiles);
    wire                   next_tile_valid = next_tile[NEXT_TILE_W-1];
    wire [DIM_BITS-1:0]    next_tile_m = next_tile[3*DIM_BITS-1:2*DIM_BITS];
    wire [DIM_BITS-1:0]    next_tile_n = next_tile[2*DIM_BITS-1:1*DIM_BITS];
    wire [DIM_BITS-1:0]    next_tile_k = next_tile[1*DIM_BITS-1:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= ST_IDLE;
            busy        <= 1'b0;
            done        <= 1'b0;
            error       <= 1'b0;
            error_code  <= ERR_NONE;
            feeder_act_wr_en <= 1'b0;
            feeder_wgt_wr_en <= 1'b0;
            feeder_start     <= 1'b0;
            array_acc_clear  <= 1'b0;
            act_db_rd_en     <= 1'b0;
            wgt_db_rd_en     <= 1'b0;
            act_db_swap_req  <= 1'b0;
            wgt_db_swap_req  <= 1'b0;
            act_swap_seen    <= 1'b0;
            wgt_swap_seen    <= 1'b0;
            out_sram_wr_en   <= 1'b0;
            m_tile_idx  <= {DIM_BITS{1'b0}};
            n_tile_idx  <= {DIM_BITS{1'b0}};
            k_tile_idx  <= {DIM_BITS{1'b0}};
            act_row_cnt <= {DIM_BITS{1'b0}};
            act_k_cnt   <= {DIM_BITS{1'b0}};
            wgt_col_cnt <= {DIM_BITS{1'b0}};
            wgt_k_cnt   <= {DIM_BITS{1'b0}};
            act_issue_done  <= 1'b0;
            act_waiting     <= 1'b0;
            wgt_issue_done  <= 1'b0;
            wgt_waiting     <= 1'b0;
            collect_row_cnt <= {DIM_BITS{1'b0}};
            collect_col_cnt <= {DIM_BITS{1'b0}};
            ld_valid <= 1'b0;
        end else begin
            done  <= 1'b0;
            error <= 1'b0;
            feeder_act_wr_en <= 1'b0;
            feeder_wgt_wr_en <= 1'b0;
            feeder_start     <= 1'b0;
            array_acc_clear  <= 1'b0;
            out_sram_wr_en   <= 1'b0;
            act_db_swap_req  <= 1'b0;
            wgt_db_swap_req  <= 1'b0;

            if (act_wrfifo_overflow || wgt_wrfifo_overflow) begin
                error      <= 1'b1;
                error_code <= ERR_WRFIFO_OVERFLOW;
            end

            case (state)
                ST_IDLE: begin
                    busy <= 1'b0;
                    if (start) begin
                        m_r  <= matrix_m;
                        n_r  <= matrix_n;
                        k_r  <= matrix_k;
                        busy <= 1'b1;
                        state <= ST_VALIDATE;
                    end
                end

                ST_VALIDATE: begin
                    if (m_r == {DIM_BITS{1'b0}} || n_r == {DIM_BITS{1'b0}} || k_r == {DIM_BITS{1'b0}}) begin
                        error_code <= ERR_ZERO_DIM;
                        state <= ST_ERR;
                    end else if (m_r > MAX_M || n_r > MAX_N || k_r > MAX_K) begin
                        error_code <= ERR_DIM_TOO_LARGE;
                        state <= ST_ERR;
                    end else begin
                        m_tiles <= (m_r + ARRAY_ROWS - 1) / ARRAY_ROWS;
                        n_tiles <= (n_r + ARRAY_COLS - 1) / ARRAY_COLS;
                        k_tiles <= (k_r + K_MAX - 1) / K_MAX;
                        m_tile_idx <= {DIM_BITS{1'b0}};
                        n_tile_idx <= {DIM_BITS{1'b0}};

                        ld_valid       <= 1'b1;
                        ld_m0          <= {DIM_BITS{1'b0}};
                        ld_n0          <= {DIM_BITS{1'b0}};
                        ld_k0          <= {DIM_BITS{1'b0}};
                        ld_rows        <= f_tile_len({DIM_BITS{1'b0}}, m_r, ARRAY_ROWS[DIM_BITS-1:0]);
                        ld_cols        <= f_tile_len({DIM_BITS{1'b0}}, n_r, ARRAY_COLS[DIM_BITS-1:0]);
                        ld_klen        <= f_tile_len({DIM_BITS{1'b0}}, k_r, K_MAX[DIM_BITS-1:0]);
                        ld_act_row_cnt <= {DIM_BITS{1'b0}};
                        ld_act_k_cnt   <= {DIM_BITS{1'b0}};
                        ld_act_issue_done <= 1'b0;
                        ld_act_waiting    <= 1'b0;
                        ld_wgt_col_cnt <= {DIM_BITS{1'b0}};
                        ld_wgt_k_cnt   <= {DIM_BITS{1'b0}};
                        ld_wgt_issue_done <= 1'b0;
                        ld_wgt_waiting    <= 1'b0;

                        state <= ST_INIT_TILE;
                    end
                end

                ST_INIT_TILE: begin
                    m0 <= m_tile_idx * ARRAY_ROWS;
                    n0 <= n_tile_idx * ARRAY_COLS;
                    rows_this_tile <= ((m_r - m_tile_idx*ARRAY_ROWS) < ARRAY_ROWS) ? (m_r - m_tile_idx*ARRAY_ROWS) : ARRAY_ROWS[DIM_BITS-1:0];
                    cols_this_tile <= ((n_r - n_tile_idx*ARRAY_COLS) < ARRAY_COLS) ? (n_r - n_tile_idx*ARRAY_COLS) : ARRAY_COLS[DIM_BITS-1:0];
                    k_tile_idx <= {DIM_BITS{1'b0}};
                    state <= ST_CLEAR_ACC;
                end

                ST_CLEAR_ACC: begin
                    array_acc_clear <= 1'b1;
                    k0 <= k_tile_idx * K_MAX;
                    k_len_this <= (((k_r - k_tile_idx*K_MAX) < K_MAX) ? (k_r - k_tile_idx*K_MAX) : K_MAX[DIM_BITS-1:0]);
                    act_row_cnt <= {DIM_BITS{1'b0}};
                    act_k_cnt   <= {DIM_BITS{1'b0}};
                    act_issue_done  <= 1'b0;
                    act_waiting     <= 1'b0;
                    wgt_col_cnt <= {DIM_BITS{1'b0}};
                    wgt_k_cnt   <= {DIM_BITS{1'b0}};
                    wgt_issue_done  <= 1'b0;
                    wgt_waiting     <= 1'b0;
                    act_db_rd_en <= 1'b0;
                    wgt_db_rd_en <= 1'b0;
                    act_swap_seen <= 1'b0;
                    wgt_swap_seen <= 1'b0;
                    state <= ST_NEED_SWAP;
                end

                ST_NEED_SWAP: begin
                    if (ld_act_issue_done && ld_wgt_issue_done) begin
                        act_db_swap_req <= 1'b1;
                        wgt_db_swap_req <= 1'b1;
                        act_swap_seen   <= 1'b0;
                        wgt_swap_seen   <= 1'b0;
                        state <= ST_SWAP_WAIT;
                    end
                end

                ST_SWAP_WAIT: begin
                    if (act_db_swap_done) act_swap_seen <= 1'b1;
                    if (wgt_db_swap_done) wgt_swap_seen <= 1'b1;
                    if (act_db_swap_busy) act_db_swap_req <= 1'b1;
                    if (wgt_db_swap_busy) wgt_db_swap_req <= 1'b1;

                    if ((act_swap_seen || act_db_swap_done) && (wgt_swap_seen || wgt_db_swap_done)) begin
                        ld_valid <= next_tile_valid;
                        if (next_tile_valid) begin
                            ld_m0   <= f_tile_base(next_tile_m, ARRAY_ROWS[DIM_BITS-1:0]);
                            ld_rows <= f_tile_len(next_tile_m, m_r, ARRAY_ROWS[DIM_BITS-1:0]);
                            ld_n0   <= f_tile_base(next_tile_n, ARRAY_COLS[DIM_BITS-1:0]);
                            ld_cols <= f_tile_len(next_tile_n, n_r, ARRAY_COLS[DIM_BITS-1:0]);
                            ld_k0   <= f_tile_base(next_tile_k, K_MAX[DIM_BITS-1:0]);
                            ld_klen <= f_tile_len(next_tile_k, k_r, K_MAX[DIM_BITS-1:0]);
                        end
                        ld_act_row_cnt <= {DIM_BITS{1'b0}};
                        ld_act_k_cnt   <= {DIM_BITS{1'b0}};
                        ld_act_issue_done <= !next_tile_valid;
                        ld_act_waiting    <= 1'b0;
                        ld_wgt_col_cnt <= {DIM_BITS{1'b0}};
                        ld_wgt_k_cnt   <= {DIM_BITS{1'b0}};
                        ld_wgt_issue_done <= !next_tile_valid;
                        ld_wgt_waiting    <= 1'b0;

                        state <= ST_COPY_TO_FEEDER;
                    end
                end

                ST_COPY_TO_FEEDER: begin
                    if (!act_issue_done) begin
                        if (!act_waiting) begin
                            act_db_rd_en   <= 1'b1;
                            act_db_rd_addr <= act_row_cnt*K_MAX + act_k_cnt;
                            act_waiting    <= 1'b1;
                        end else begin
                            act_db_rd_en <= 1'b0;
                            if (act_db_rd_valid) begin
                                feeder_act_wr_en   <= 1'b1;
                                feeder_act_wr_row  <= act_row_cnt[FEEDER_ROW_BITS-1:0];
                                feeder_act_wr_k    <= act_k_cnt[K_BITS-1:0];
                                feeder_act_wr_data <= act_db_rd_data;
                                act_waiting <= 1'b0;
                                if (act_k_cnt == k_len_this - 1'b1) begin
                                    act_k_cnt <= {DIM_BITS{1'b0}};
                                    if (act_row_cnt == rows_this_tile - 1'b1)
                                        act_issue_done <= 1'b1;
                                    else
                                        act_row_cnt <= act_row_cnt + 1'b1;
                                end else begin
                                    act_k_cnt <= act_k_cnt + 1'b1;
                                end
                            end
                        end
                    end else begin
                        act_db_rd_en <= 1'b0;
                    end

                    if (!wgt_issue_done) begin
                        if (!wgt_waiting) begin
                            wgt_db_rd_en   <= 1'b1;
                            wgt_db_rd_addr <= wgt_col_cnt*K_MAX + wgt_k_cnt;
                            wgt_waiting    <= 1'b1;
                        end else begin
                            wgt_db_rd_en <= 1'b0;
                            if (wgt_db_rd_valid) begin
                                feeder_wgt_wr_en   <= 1'b1;
                                feeder_wgt_wr_col  <= wgt_col_cnt[FEEDER_COL_BITS-1:0];
                                feeder_wgt_wr_k    <= wgt_k_cnt[K_BITS-1:0];
                                feeder_wgt_wr_data <= wgt_db_rd_data;
                                wgt_waiting <= 1'b0;
                                if (wgt_k_cnt == k_len_this - 1'b1) begin
                                    wgt_k_cnt <= {DIM_BITS{1'b0}};
                                    if (wgt_col_cnt == cols_this_tile - 1'b1)
                                        wgt_issue_done <= 1'b1;
                                    else
                                        wgt_col_cnt <= wgt_col_cnt + 1'b1;
                                end else begin
                                    wgt_k_cnt <= wgt_k_cnt + 1'b1;
                                end
                            end
                        end
                    end else begin
                        wgt_db_rd_en <= 1'b0;
                    end

                    if (act_issue_done && wgt_issue_done)
                        state <= ST_START_FEEDER;
                end

                ST_START_FEEDER: begin
                    feeder_start <= 1'b1;
                    feeder_k_len <= k_len_this;
                    state <= ST_WAIT_FEEDER;
                end

                ST_WAIT_FEEDER: begin
                    if (feeder_error) begin
                        error_code <= ERR_FEEDER;
                        state <= ST_ERR;
                    end else if (feeder_done) begin
                        state <= ST_ADVANCE_K;
                    end
                end

                ST_ADVANCE_K: begin
                    if (k_tile_idx == k_tiles - 1'b1) begin
                        collect_row_cnt <= {DIM_BITS{1'b0}};
                        collect_col_cnt <= {DIM_BITS{1'b0}};
                        state <= ST_COLLECT_OUT;
                    end else begin
                        k_tile_idx <= k_tile_idx + 1'b1;
                        k0 <= (k_tile_idx + 1'b1) * K_MAX;
                        k_len_this <= (((k_r - (k_tile_idx+1'b1)*K_MAX) < K_MAX) ? (k_r - (k_tile_idx+1'b1)*K_MAX) : K_MAX[DIM_BITS-1:0]);
                        act_row_cnt <= {DIM_BITS{1'b0}};
                        act_k_cnt   <= {DIM_BITS{1'b0}};
                        act_issue_done  <= 1'b0;
                        act_waiting     <= 1'b0;
                        wgt_col_cnt <= {DIM_BITS{1'b0}};
                        wgt_k_cnt   <= {DIM_BITS{1'b0}};
                        wgt_issue_done  <= 1'b0;
                        wgt_waiting     <= 1'b0;
                        act_db_rd_en <= 1'b0;
                        wgt_db_rd_en <= 1'b0;
                        act_swap_seen <= 1'b0;
                        wgt_swap_seen <= 1'b0;
                        state <= ST_NEED_SWAP;
                    end
                end

                ST_COLLECT_OUT: begin
                    out_sram_wr_en   <= 1'b1;
                    out_sram_wr_addr <= (m0 + collect_row_cnt) * MAX_N + (n0 + collect_col_cnt);
                    out_sram_wr_data <= array_acc_out_flat[(collect_row_cnt*ARRAY_COLS + collect_col_cnt)*ACC_WIDTH +: ACC_WIDTH];
                    if (collect_col_cnt == cols_this_tile - 1'b1) begin
                        collect_col_cnt <= {DIM_BITS{1'b0}};
                        if (collect_row_cnt == rows_this_tile - 1'b1)
                            state <= ST_ADVANCE_TILE;
                        else
                            collect_row_cnt <= collect_row_cnt + 1'b1;
                    end else begin
                        collect_col_cnt <= collect_col_cnt + 1'b1;
                    end
                end

                ST_ADVANCE_TILE: begin
                    if (n_tile_idx == n_tiles - 1'b1) begin
                        n_tile_idx <= {DIM_BITS{1'b0}};
                        if (m_tile_idx == m_tiles - 1'b1) begin
                            state <= ST_COMPLETE;
                        end else begin
                            m_tile_idx <= m_tile_idx + 1'b1;
                            state <= ST_INIT_TILE;
                        end
                    end else begin
                        n_tile_idx <= n_tile_idx + 1'b1;
                        state <= ST_INIT_TILE;
                    end
                end

                ST_COMPLETE: begin
                    busy <= 1'b0;
                    done <= 1'b1;
                    state <= ST_IDLE;
                end

                ST_ERR: begin
                    error <= 1'b1;
                    busy  <= 1'b0;
                    state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

    // fetches the tile ahead of compute into the inactive double buffer side, holding each request steady across stall cycles so a losing arbitration round retries instead of getting dropped
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ld_act_bank_en   <= 1'b0;
            ld_act_bank_addr <= {ACT_ADDR_WIDTH{1'b0}};
            act_db_wr_en     <= 1'b0;
            ld_wgt_bank_en   <= 1'b0;
            ld_wgt_bank_addr <= {WGT_ADDR_WIDTH{1'b0}};
            wgt_db_wr_en     <= 1'b0;
        end else begin
            act_db_wr_en   <= 1'b0;
            wgt_db_wr_en   <= 1'b0;
            ld_act_bank_en <= 1'b0;
            ld_wgt_bank_en <= 1'b0;

            if (ld_valid && !ld_act_issue_done) begin
                if (!ld_act_waiting) begin
                    ld_act_bank_en   <= 1'b1;
                    ld_act_bank_addr <= (ld_m0 + ld_act_row_cnt) * MAX_K + (ld_k0 + ld_act_k_cnt);
                    ld_act_waiting   <= 1'b1;
                end else if (act_p0_rd_valid) begin
                    act_db_wr_en   <= 1'b1;
                    act_db_wr_addr <= ld_act_row_cnt*K_MAX + ld_act_k_cnt;
                    act_db_wr_data <= act_p0_rd_data;
                    ld_act_waiting <= 1'b0;
                    if (ld_act_k_cnt == ld_klen - 1'b1) begin
                        ld_act_k_cnt <= {DIM_BITS{1'b0}};
                        if (ld_act_row_cnt == ld_rows - 1'b1)
                            ld_act_issue_done <= 1'b1;
                        else
                            ld_act_row_cnt <= ld_act_row_cnt + 1'b1;
                    end else begin
                        ld_act_k_cnt <= ld_act_k_cnt + 1'b1;
                    end
                end else begin
                    // a bank conflict stalled this request so retry the same address
                    ld_act_bank_en <= 1'b1;
                end
            end

            if (ld_valid && !ld_wgt_issue_done) begin
                if (!ld_wgt_waiting) begin
                    ld_wgt_bank_en   <= 1'b1;
                    ld_wgt_bank_addr <= (ld_k0 + ld_wgt_k_cnt) * MAX_N + (ld_n0 + ld_wgt_col_cnt);
                    ld_wgt_waiting   <= 1'b1;
                end else if (wgt_p0_rd_valid) begin
                    wgt_db_wr_en   <= 1'b1;
                    wgt_db_wr_addr <= ld_wgt_col_cnt*K_MAX + ld_wgt_k_cnt;
                    wgt_db_wr_data <= wgt_p0_rd_data;
                    ld_wgt_waiting <= 1'b0;
                    if (ld_wgt_k_cnt == ld_klen - 1'b1) begin
                        ld_wgt_k_cnt <= {DIM_BITS{1'b0}};
                        if (ld_wgt_col_cnt == ld_cols - 1'b1)
                            ld_wgt_issue_done <= 1'b1;
                        else
                            ld_wgt_col_cnt <= ld_wgt_col_cnt + 1'b1;
                    end else begin
                        ld_wgt_k_cnt <= ld_wgt_k_cnt + 1'b1;
                    end
                end else begin
                    // a bank conflict stalled this request so retry the same address
                    ld_wgt_bank_en <= 1'b1;
                end
            end
        end
    end

endmodule
