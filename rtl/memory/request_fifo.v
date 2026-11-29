// synchronous valid ready FIFO that lets a single cycle producer pulse survive a consumer port backpressuring for several cycles
module request_fifo #(
    parameter DATA_WIDTH = 8,
    parameter DEPTH      = 4,
    parameter PTR_BITS   = $clog2(DEPTH + 1)
) (
    input  wire                  clk,
    input  wire                  rst_n,

    input  wire                  wr_valid,
    input  wire [DATA_WIDTH-1:0] wr_data,
    output wire                  wr_ready,

    output wire                  rd_valid,
    output wire [DATA_WIDTH-1:0] rd_data,
    input  wire                  rd_ready,

    output wire                  full,
    output wire                  empty,
    output reg  [PTR_BITS-1:0]   count
);

    generate
        if (DATA_WIDTH < 1) begin : PARAM_CHECK_DATA_WIDTH
            request_fifo_requires_DATA_WIDTH_to_be_at_least_1 violation();
        end
        if (DEPTH < 1) begin : PARAM_CHECK_DEPTH
            request_fifo_requires_DEPTH_to_be_at_least_1 violation();
        end
    endgenerate

    localparam IDX_BITS = (DEPTH > 1) ? $clog2(DEPTH) : 1;

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];
    reg [IDX_BITS-1:0]   wr_ptr;
    reg [IDX_BITS-1:0]   rd_ptr;

    assign full     = (count == DEPTH);
    assign empty    = (count == 0);
    assign wr_ready = !full;
    assign rd_valid = !empty;
    assign rd_data  = mem[rd_ptr];

    wire do_wr = wr_valid && wr_ready;
    wire do_rd = rd_valid && rd_ready;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= {IDX_BITS{1'b0}};
            rd_ptr <= {IDX_BITS{1'b0}};
            count  <= {PTR_BITS{1'b0}};
        end else begin
            if (do_wr) begin
                mem[wr_ptr] <= wr_data;
                wr_ptr      <= (wr_ptr == DEPTH - 1) ? {IDX_BITS{1'b0}} : wr_ptr + 1'b1;
            end
            if (do_rd) begin
                rd_ptr <= (rd_ptr == DEPTH - 1) ? {IDX_BITS{1'b0}} : rd_ptr + 1'b1;
            end
            case ({do_wr, do_rd})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: count <= count;
            endcase
        end
    end

endmodule
