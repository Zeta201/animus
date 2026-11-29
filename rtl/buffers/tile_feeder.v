// Loads an activation/weight tile, then streams it into a pe_array with the row/column skew the systolic dataflow needs.
module tile_feeder #(
    parameter ARRAY_ROWS = 4,
    parameter ARRAY_COLS = 4,
    parameter ACT_WIDTH  = 8,
    parameter WGT_WIDTH  = 8,
    parameter K_MAX      = 16,
    parameter K_BITS     = $clog2(K_MAX + 1),
    parameter ROW_BITS   = (ARRAY_ROWS > 1) ? $clog2(ARRAY_ROWS) : 1,
    parameter COL_BITS   = (ARRAY_COLS > 1) ? $clog2(ARRAY_COLS) : 1
) (
    input  wire                             clk,
    input  wire                             rst_n,

    input  wire                             act_wr_en,
    input  wire [ROW_BITS-1:0]              act_wr_row,
    input  wire [K_BITS-1:0]                act_wr_k,
    input  wire signed [ACT_WIDTH-1:0]      act_wr_data,

    input  wire                             wgt_wr_en,
    input  wire [COL_BITS-1:0]              wgt_wr_col,
    input  wire [K_BITS-1:0]                wgt_wr_k,
    input  wire signed [WGT_WIDTH-1:0]      wgt_wr_data,

    input  wire                             start,
    input  wire [K_BITS-1:0]                k_len,
    output reg                              busy,
    output reg                              done,
    output reg                              error,

    output wire                                    valid_out,
    output wire signed [ARRAY_ROWS*ACT_WIDTH-1:0]  act_out_flat,
    output wire signed [ARRAY_COLS*WGT_WIDTH-1:0]  wgt_out_flat
);

    localparam SKEW_MAX = ARRAY_ROWS + ARRAY_COLS - 2;
    localparam CNT_W    = $clog2(SKEW_MAX + K_MAX + 1) + 1;

    generate
        if (K_MAX < 1) begin : PARAM_CHECK_K_MAX
            tile_feeder_requires_K_MAX_to_be_at_least_1 violation();
        end
        if (ARRAY_ROWS < 1) begin : PARAM_CHECK_ROWS
            tile_feeder_requires_ARRAY_ROWS_to_be_at_least_1 violation();
        end
        if (ARRAY_COLS < 1) begin : PARAM_CHECK_COLS
            tile_feeder_requires_ARRAY_COLS_to_be_at_least_1 violation();
        end
    endgenerate

    reg signed [ACT_WIDTH-1:0] act_mem [0:ARRAY_ROWS-1][0:K_MAX-1];
    reg signed [WGT_WIDTH-1:0] wgt_mem [0:ARRAY_COLS-1][0:K_MAX-1];

    reg [CNT_W-1:0] cnt;
    reg [K_BITS-1:0] k_len_r;
    reg [CNT_W-1:0] stream_len;

    wire act_wr_valid = act_wr_en && !busy && (act_wr_row < ARRAY_ROWS) && (act_wr_k < K_MAX);
    wire wgt_wr_valid = wgt_wr_en && !busy && (wgt_wr_col < ARRAY_COLS) && (wgt_wr_k < K_MAX);
    wire act_wr_bad   = act_wr_en && !busy && !act_wr_valid;
    wire wgt_wr_bad   = wgt_wr_en && !busy && !wgt_wr_valid;
    wire k_len_bad    = start && !busy && (k_len == {K_BITS{1'b0}} || k_len > K_MAX);

    always @(posedge clk) begin
        if (act_wr_valid) act_mem[act_wr_row][act_wr_k] <= act_wr_data;
        if (wgt_wr_valid) wgt_mem[wgt_wr_col][wgt_wr_k] <= wgt_wr_data;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy       <= 1'b0;
            done       <= 1'b0;
            error      <= 1'b0;
            cnt        <= {CNT_W{1'b0}};
            k_len_r    <= {K_BITS{1'b0}};
            stream_len <= {CNT_W{1'b0}};
        end else begin
            done  <= 1'b0;
            error <= act_wr_bad || wgt_wr_bad || k_len_bad;
            if (start && !busy && !k_len_bad) begin
                busy       <= 1'b1;
                cnt        <= {CNT_W{1'b0}};
                k_len_r    <= k_len;
                stream_len <= SKEW_MAX + k_len;
            end else if (busy) begin
                if (cnt == stream_len - 1'b1) begin
                    busy <= 1'b0;
                    done <= 1'b1;
                end else begin
                    cnt <= cnt + 1'b1;
                end
            end
        end
    end

    integer i;
    reg signed [ACT_WIDTH-1:0] act_mux [0:ARRAY_ROWS-1];
    reg [CNT_W-1:0] act_idx;
    always @* begin
        for (i = 0; i < ARRAY_ROWS; i = i + 1) begin
            if (busy && cnt >= i) begin
                act_idx = cnt - i;
                act_mux[i] = (act_idx < k_len_r) ? act_mem[i][act_idx] : {ACT_WIDTH{1'b0}};
            end else begin
                act_mux[i] = {ACT_WIDTH{1'b0}};
            end
        end
    end

    integer j;
    reg signed [WGT_WIDTH-1:0] wgt_mux [0:ARRAY_COLS-1];
    reg [CNT_W-1:0] wgt_idx;
    always @* begin
        for (j = 0; j < ARRAY_COLS; j = j + 1) begin
            if (busy && cnt >= j) begin
                wgt_idx = cnt - j;
                wgt_mux[j] = (wgt_idx < k_len_r) ? wgt_mem[j][wgt_idx] : {WGT_WIDTH{1'b0}};
            end else begin
                wgt_mux[j] = {WGT_WIDTH{1'b0}};
            end
        end
    end

    genvar gr, gc;
    generate
        for (gr = 0; gr < ARRAY_ROWS; gr = gr + 1) begin : ACT_PACK
            assign act_out_flat[gr*ACT_WIDTH +: ACT_WIDTH] = act_mux[gr];
        end
        for (gc = 0; gc < ARRAY_COLS; gc = gc + 1) begin : WGT_PACK
            assign wgt_out_flat[gc*WGT_WIDTH +: WGT_WIDTH] = wgt_mux[gc];
        end
    endgenerate

    assign valid_out = busy && (cnt < k_len_r);

endmodule
