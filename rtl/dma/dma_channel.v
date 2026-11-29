// moves row_count rows of row_len elements each from a source memory port to a destination memory port, incrementing the source and destination base address by their own configurable stride between rows, so a single channel serves as either a read engine or a write engine depending only on which side it is wired to
module dma_channel #(
    parameter DATA_WIDTH  = 8,
    parameter ADDR_WIDTH  = 16,
    parameter MAX_ROW_LEN = 256,
    parameter MAX_ROWS    = 64,
    parameter MAX_BURST   = 32
) (
    input  wire                        clk,
    input  wire                        rst_n,

    input  wire                        start,
    input  wire [$clog2(MAX_ROW_LEN+1)-1:0] row_len,
    input  wire [$clog2(MAX_ROWS+1)-1:0]    row_count,
    input  wire [ADDR_WIDTH-1:0]       src_base,
    input  wire [ADDR_WIDTH-1:0]       dst_base,
    input  wire [ADDR_WIDTH-1:0]       src_stride,
    input  wire [ADDR_WIDTH-1:0]       dst_stride,
    input  wire [$clog2(MAX_BURST+1)-1:0]   burst_len,
    input  wire [ADDR_WIDTH-1:0]       src_depth,
    input  wire [ADDR_WIDTH-1:0]       dst_depth,

    output reg                         busy,
    output reg                         done,
    output reg                         error,
    output reg  [2:0]                  error_code,

    output reg                         bus_req,
    input  wire                        bus_gnt,
    output reg                         src_en,
    output reg  [ADDR_WIDTH-1:0]       src_addr,
    input  wire [DATA_WIDTH-1:0]       src_rd_data,
    input  wire                        src_rd_valid,

    output reg                         dst_en,
    output reg                         dst_we,
    output reg  [ADDR_WIDTH-1:0]       dst_addr,
    output reg  [DATA_WIDTH-1:0]       dst_wr_data
);

    localparam ROW_LEN_BITS = $clog2(MAX_ROW_LEN + 1);
    localparam ROWS_BITS    = $clog2(MAX_ROWS + 1);
    localparam BURST_BITS   = $clog2(MAX_BURST + 1);

    localparam ERR_NONE          = 3'd0;
    localparam ERR_ZERO_LEN      = 3'd1;
    localparam ERR_OUT_OF_RANGE  = 3'd2;

    localparam ST_IDLE     = 2'd0;
    localparam ST_VALIDATE = 2'd1;
    localparam ST_TRANSFER = 2'd2;
    localparam ST_ERR      = 2'd3;

    generate
        if (DATA_WIDTH < 1) begin : PARAM_CHECK_DATA_WIDTH
            dma_channel_requires_DATA_WIDTH_to_be_at_least_1 violation();
        end
        if (ADDR_WIDTH < 1) begin : PARAM_CHECK_ADDR_WIDTH
            dma_channel_requires_ADDR_WIDTH_to_be_at_least_1 violation();
        end
        if (MAX_ROW_LEN < 1) begin : PARAM_CHECK_MAX_ROW_LEN
            dma_channel_requires_MAX_ROW_LEN_to_be_at_least_1 violation();
        end
        if (MAX_ROWS < 1) begin : PARAM_CHECK_MAX_ROWS
            dma_channel_requires_MAX_ROWS_to_be_at_least_1 violation();
        end
        if (MAX_BURST < 1) begin : PARAM_CHECK_MAX_BURST
            dma_channel_requires_MAX_BURST_to_be_at_least_1 violation();
        end
    endgenerate

    reg [1:0] state;
    reg [ROW_LEN_BITS-1:0] row_len_r;
    reg [ROWS_BITS-1:0]    row_count_r;
    reg [ADDR_WIDTH-1:0]   src_stride_r, dst_stride_r;
    reg [BURST_BITS-1:0]   burst_len_r;
    reg [ADDR_WIDTH-1:0]   src_depth_r, dst_depth_r;

    reg [ROWS_BITS-1:0]    row_cnt;
    reg [ROW_LEN_BITS-1:0] col_cnt;
    reg [ADDR_WIDTH-1:0]   src_row_base, dst_row_base;
    reg [BURST_BITS-1:0]   burst_cnt;
    reg                    waiting;
    reg                    yield_pending;

    wire [ADDR_WIDTH-1:0] src_addr_next = src_row_base + col_cnt;
    wire [ADDR_WIDTH-1:0] dst_addr_next = dst_row_base + col_cnt;
    wire addr_in_range = (src_addr_next < src_depth_r) && (dst_addr_next < dst_depth_r);
    wire last_element = (col_cnt == row_len_r - 1'b1) && (row_cnt == row_count_r - 1'b1);
    wire last_col = (col_cnt == row_len_r - 1'b1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= ST_IDLE;
            busy        <= 1'b0;
            done        <= 1'b0;
            error       <= 1'b0;
            error_code  <= ERR_NONE;
            bus_req     <= 1'b0;
            src_en      <= 1'b0;
            dst_en      <= 1'b0;
            dst_we      <= 1'b0;
            waiting     <= 1'b0;
            yield_pending <= 1'b0;
        end else begin
            done   <= 1'b0;
            error  <= 1'b0;
            dst_en <= 1'b0;
            dst_we <= 1'b0;

            case (state)
                ST_IDLE: begin
                    busy <= 1'b0;
                    bus_req <= 1'b0;
                    src_en  <= 1'b0;
                    if (start) begin
                        row_len_r    <= row_len;
                        row_count_r  <= row_count;
                        src_stride_r <= src_stride;
                        dst_stride_r <= dst_stride;
                        burst_len_r  <= burst_len;
                        src_depth_r  <= src_depth;
                        dst_depth_r  <= dst_depth;
                        busy  <= 1'b1;
                        state <= ST_VALIDATE;
                    end
                end

                ST_VALIDATE: begin
                    if (row_len_r == {ROW_LEN_BITS{1'b0}} || row_count_r == {ROWS_BITS{1'b0}} || burst_len_r == {BURST_BITS{1'b0}}) begin
                        error_code <= ERR_ZERO_LEN;
                        state <= ST_ERR;
                    end else begin
                        src_row_base  <= src_base;
                        dst_row_base  <= dst_base;
                        row_cnt       <= {ROWS_BITS{1'b0}};
                        col_cnt       <= {ROW_LEN_BITS{1'b0}};
                        burst_cnt     <= {BURST_BITS{1'b0}};
                        waiting       <= 1'b0;
                        yield_pending <= 1'b0;
                        state <= ST_TRANSFER;
                    end
                end

                ST_TRANSFER: begin
                    if (!waiting) begin
                        if (yield_pending) begin
                            bus_req <= 1'b0;
                            yield_pending <= 1'b0;
                        end else begin
                            bus_req <= 1'b1;
                            if (bus_gnt) begin
                                if (!addr_in_range) begin
                                    error_code <= ERR_OUT_OF_RANGE;
                                    bus_req <= 1'b0;
                                    state <= ST_ERR;
                                end else begin
                                    src_en   <= 1'b1;
                                    src_addr <= src_addr_next;
                                    waiting  <= 1'b1;
                                end
                            end
                        end
                    end else begin
                        bus_req <= 1'b0;
                        src_en  <= 1'b0;
                        if (src_rd_valid) begin
                            dst_en      <= 1'b1;
                            dst_we      <= 1'b1;
                            dst_addr    <= dst_addr_next;
                            dst_wr_data <= src_rd_data;
                            waiting     <= 1'b0;

                            if (burst_cnt == burst_len_r - 1'b1) begin
                                burst_cnt     <= {BURST_BITS{1'b0}};
                                yield_pending <= 1'b1;
                            end else begin
                                burst_cnt <= burst_cnt + 1'b1;
                            end

                            if (last_element) begin
                                busy  <= 1'b0;
                                done  <= 1'b1;
                                state <= ST_IDLE;
                            end else if (last_col) begin
                                col_cnt      <= {ROW_LEN_BITS{1'b0}};
                                row_cnt      <= row_cnt + 1'b1;
                                src_row_base <= src_row_base + src_stride_r;
                                dst_row_base <= dst_row_base + dst_stride_r;
                            end else begin
                                col_cnt <= col_cnt + 1'b1;
                            end
                        end
                    end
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
