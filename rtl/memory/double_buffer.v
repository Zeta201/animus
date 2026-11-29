// Ping pong tile buffer where writes always target the inactive buffer and reads always target the active buffer, and a swap request is deferred rather than performed while a read is in flight.
module double_buffer #(
    parameter DATA_WIDTH = 8,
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

    input  wire                  swap_req,
    output reg                   swap_done,
    output reg                   swap_busy,
    output reg                   active_sel,

    output reg                   error
);

    generate
        if (DATA_WIDTH < 1) begin : PARAM_CHECK_DATA_WIDTH
            double_buffer_requires_DATA_WIDTH_to_be_at_least_1 violation();
        end
        if (ADDR_WIDTH < 1) begin : PARAM_CHECK_ADDR_WIDTH
            double_buffer_requires_ADDR_WIDTH_to_be_at_least_1 violation();
        end
        if (DEPTH < 1) begin : PARAM_CHECK_DEPTH
            double_buffer_requires_DEPTH_to_be_at_least_1 violation();
        end
        if (DEPTH > (1 << ADDR_WIDTH)) begin : PARAM_CHECK_ADDR_RANGE
            double_buffer_requires_ADDR_WIDTH_wide_enough_for_DEPTH violation();
        end
    endgenerate

    reg [DATA_WIDTH-1:0] buf0 [0:DEPTH-1];
    reg [DATA_WIDTH-1:0] buf1 [0:DEPTH-1];

    wire wr_valid = wr_en && (wr_addr < DEPTH);
    wire rd_access_valid = rd_en && (rd_addr < DEPTH);
    wire wr_bad = wr_en && !wr_valid;
    wire rd_bad = rd_en && !rd_access_valid;
    wire swap_unsafe = rd_en;

    always @(posedge clk) begin
        if (wr_valid) begin
            if (active_sel == 1'b0) buf1[wr_addr] <= wr_data;
            else                    buf0[wr_addr] <= wr_data;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_data    <= {DATA_WIDTH{1'b0}};
            rd_valid   <= 1'b0;
            error      <= 1'b0;
            active_sel <= 1'b0;
            swap_done  <= 1'b0;
            swap_busy  <= 1'b0;
        end else begin
            rd_valid  <= rd_access_valid;
            error     <= wr_bad || rd_bad;
            swap_done <= swap_req && !swap_unsafe;
            swap_busy <= swap_req && swap_unsafe;

            if (rd_access_valid) begin
                if (active_sel == 1'b0) rd_data <= buf0[rd_addr];
                else                    rd_data <= buf1[rd_addr];
            end

            if (swap_req && !swap_unsafe) active_sel <= !active_sel;
        end
    end

endmodule
