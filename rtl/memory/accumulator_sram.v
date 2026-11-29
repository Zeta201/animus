// Synchronous accumulator memory with a one cycle registered read latency, read before write ordering on a same cycle same address access, and a reset that clears only the control outputs not the memory contents.
module accumulator_sram #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 8,
    parameter DEPTH      = 256
) (
    input  wire                  clk,
    input  wire                  rst_n,

    input  wire                  wr_en,
    input  wire [ADDR_WIDTH-1:0] wr_addr,
    input  wire [DATA_WIDTH-1:0] wr_data,

    input  wire                  rd_en,
    input  wire [ADDR_WIDTH-1:0] rd_addr,
    output reg  [DATA_WIDTH-1:0] rd_data,
    output reg                   rd_valid,

    output reg                   error
);

    generate
        if (DATA_WIDTH < 1) begin : PARAM_CHECK_DATA_WIDTH
            accumulator_sram_requires_DATA_WIDTH_to_be_at_least_1 violation();
        end
        if (ADDR_WIDTH < 1) begin : PARAM_CHECK_ADDR_WIDTH
            accumulator_sram_requires_ADDR_WIDTH_to_be_at_least_1 violation();
        end
        if (DEPTH < 1) begin : PARAM_CHECK_DEPTH
            accumulator_sram_requires_DEPTH_to_be_at_least_1 violation();
        end
        if (DEPTH > (1 << ADDR_WIDTH)) begin : PARAM_CHECK_ADDR_RANGE
            accumulator_sram_requires_ADDR_WIDTH_wide_enough_for_DEPTH violation();
        end
    endgenerate

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    wire wr_valid = wr_en && (wr_addr < DEPTH);
    wire rd_access_valid = rd_en && (rd_addr < DEPTH);
    wire wr_bad = wr_en && !wr_valid;
    wire rd_bad = rd_en && !rd_access_valid;

    always @(posedge clk) begin
        if (wr_valid) mem[wr_addr] <= wr_data;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_data  <= {DATA_WIDTH{1'b0}};
            rd_valid <= 1'b0;
            error    <= 1'b0;
        end else begin
            rd_valid <= rd_access_valid;
            error    <= wr_bad || rd_bad;
            if (rd_access_valid) rd_data <= mem[rd_addr];
        end
    end

endmodule
