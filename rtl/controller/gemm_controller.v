// Tiles M N and K across tile_feeder and pe_array to execute matrix multiplication for matrices larger than the physical array.
module gemm_controller #(
    parameter ARRAY_ROWS = 4,
    parameter ARRAY_COLS = 4,
    parameter ACT_WIDTH  = 8,
    parameter WGT_WIDTH  = 8,
    parameter ACC_WIDTH  = 32,
    parameter K_MAX      = 16,
    parameter MAX_M      = 16,
    parameter MAX_N      = 16,
    parameter MAX_K      = 32,
    parameter DIM_BITS   = 16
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
    output wire signed [ACC_WIDTH-1:0] c_rd_data
);

    localparam K_BITS = $clog2(K_MAX + 1);
    localparam FEEDER_ROW_BITS = (ARRAY_ROWS > 1) ? $clog2(ARRAY_ROWS) : 1;
    localparam FEEDER_COL_BITS = (ARRAY_COLS > 1) ? $clog2(ARRAY_COLS) : 1;

    localparam ERR_NONE          = 3'd0;
    localparam ERR_ZERO_DIM      = 3'd1;
    localparam ERR_DIM_TOO_LARGE = 3'd2;
    localparam ERR_FEEDER        = 3'd3;

    localparam ST_IDLE          = 4'd0;
    localparam ST_VALIDATE      = 4'd1;
    localparam ST_INIT_TILE     = 4'd2;
    localparam ST_CLEAR_ACC     = 4'd3;
    localparam ST_LOAD_TILE     = 4'd4;
    localparam ST_START_FEEDER  = 4'd5;
    localparam ST_WAIT_FEEDER   = 4'd6;
    localparam ST_ADVANCE_K     = 4'd7;
    localparam ST_COLLECT_OUT   = 4'd8;
    localparam ST_ADVANCE_TILE  = 4'd9;
    localparam ST_COMPLETE      = 4'd10;
    localparam ST_ERR           = 4'd11;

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
    endgenerate

    reg signed [ACT_WIDTH-1:0] A_mem [0:MAX_M-1][0:MAX_K-1];
    reg signed [WGT_WIDTH-1:0] B_mem [0:MAX_K-1][0:MAX_N-1];
    reg signed [ACC_WIDTH-1:0] C_mem [0:MAX_M-1][0:MAX_N-1];

    assign c_rd_data = C_mem[c_rd_row][c_rd_col];

    wire a_wr_valid = a_wr_en && !busy && (a_wr_row < MAX_M) && (a_wr_k < MAX_K);
    wire b_wr_valid = b_wr_en && !busy && (b_wr_k < MAX_K) && (b_wr_col < MAX_N);

    always @(posedge clk) begin
        if (a_wr_valid) A_mem[a_wr_row][a_wr_k] <= a_wr_data;
        if (b_wr_valid) B_mem[b_wr_k][b_wr_col] <= b_wr_data;
    end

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
    reg act_load_done, wgt_load_done;
    reg [DIM_BITS-1:0] collect_row_cnt, collect_col_cnt;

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
            m_tile_idx  <= {DIM_BITS{1'b0}};
            n_tile_idx  <= {DIM_BITS{1'b0}};
            k_tile_idx  <= {DIM_BITS{1'b0}};
            act_row_cnt <= {DIM_BITS{1'b0}};
            act_k_cnt   <= {DIM_BITS{1'b0}};
            wgt_col_cnt <= {DIM_BITS{1'b0}};
            wgt_k_cnt   <= {DIM_BITS{1'b0}};
            act_load_done <= 1'b0;
            wgt_load_done <= 1'b0;
            collect_row_cnt <= {DIM_BITS{1'b0}};
            collect_col_cnt <= {DIM_BITS{1'b0}};
        end else begin
            done  <= 1'b0;
            error <= 1'b0;
            feeder_act_wr_en <= 1'b0;
            feeder_wgt_wr_en <= 1'b0;
            feeder_start     <= 1'b0;
            array_acc_clear  <= 1'b0;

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
                    act_load_done <= 1'b0;
                    wgt_col_cnt <= {DIM_BITS{1'b0}};
                    wgt_k_cnt   <= {DIM_BITS{1'b0}};
                    wgt_load_done <= 1'b0;
                    state <= ST_LOAD_TILE;
                end

                ST_LOAD_TILE: begin
                    if (!act_load_done) begin
                        feeder_act_wr_en   <= 1'b1;
                        feeder_act_wr_row  <= act_row_cnt[FEEDER_ROW_BITS-1:0];
                        feeder_act_wr_k    <= act_k_cnt[K_BITS-1:0];
                        feeder_act_wr_data <= A_mem[m0 + act_row_cnt][k0 + act_k_cnt];
                        if (act_k_cnt == k_len_this - 1'b1) begin
                            act_k_cnt <= {DIM_BITS{1'b0}};
                            if (act_row_cnt == rows_this_tile - 1'b1)
                                act_load_done <= 1'b1;
                            else
                                act_row_cnt <= act_row_cnt + 1'b1;
                        end else begin
                            act_k_cnt <= act_k_cnt + 1'b1;
                        end
                    end

                    if (!wgt_load_done) begin
                        feeder_wgt_wr_en   <= 1'b1;
                        feeder_wgt_wr_col  <= wgt_col_cnt[FEEDER_COL_BITS-1:0];
                        feeder_wgt_wr_k    <= wgt_k_cnt[K_BITS-1:0];
                        feeder_wgt_wr_data <= B_mem[k0 + wgt_k_cnt][n0 + wgt_col_cnt];
                        if (wgt_k_cnt == k_len_this - 1'b1) begin
                            wgt_k_cnt <= {DIM_BITS{1'b0}};
                            if (wgt_col_cnt == cols_this_tile - 1'b1)
                                wgt_load_done <= 1'b1;
                            else
                                wgt_col_cnt <= wgt_col_cnt + 1'b1;
                        end else begin
                            wgt_k_cnt <= wgt_k_cnt + 1'b1;
                        end
                    end

                    if (act_load_done && wgt_load_done)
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
                        act_load_done <= 1'b0;
                        wgt_col_cnt <= {DIM_BITS{1'b0}};
                        wgt_k_cnt   <= {DIM_BITS{1'b0}};
                        wgt_load_done <= 1'b0;
                        state <= ST_LOAD_TILE;
                    end
                end

                ST_COLLECT_OUT: begin
                    C_mem[m0 + collect_row_cnt][n0 + collect_col_cnt] <=
                        array_acc_out_flat[(collect_row_cnt*ARRAY_COLS + collect_col_cnt)*ACC_WIDTH +: ACC_WIDTH];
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

endmodule
