// translates a flat address into gemm_controller's row and column indexed c_rd interface, exposing a dma_channel source port compatible shape instead, row equals the address divided by MAX_N and column the remainder, the exact same linear encoding gemm_controller's own internal output_sram already uses for out_sram_wr_addr, so a store output transfer that uses MAX_N as its source stride lands on the right element every time. requires MAX_N to be a power of two so this division is a plain bit slice rather than a hardware divider, true of every default configuration in this project. output_sram never stalls since nothing else contends for its single read port, so this adapter is a stateless pass through, not a retrying queue like gemm_input_adapter.v
module gemm_output_adapter #(
    parameter ACC_WIDTH  = 32,
    parameter MAX_M      = 16,
    parameter MAX_N      = 16,
    parameter ROW_BITS   = $clog2(MAX_M),
    parameter COL_BITS   = $clog2(MAX_N),
    parameter ADDR_WIDTH = $clog2(MAX_M * MAX_N)
) (
    input  wire                         req_en,
    input  wire [ADDR_WIDTH-1:0]        req_addr,
    output wire [ACC_WIDTH-1:0]         rd_data,
    output wire                         rd_valid,

    output wire [ROW_BITS-1:0]          c_rd_row,
    output wire [COL_BITS-1:0]          c_rd_col,
    output wire                         c_rd_en,
    input  wire signed [ACC_WIDTH-1:0]  c_rd_data,
    input  wire                         c_rd_valid
);

    generate
        if (ACC_WIDTH < 1) begin : PARAM_CHECK_ACC_WIDTH
            gemm_output_adapter_requires_ACC_WIDTH_to_be_at_least_1 violation();
        end
        if (MAX_M < 1) begin : PARAM_CHECK_MAX_M
            gemm_output_adapter_requires_MAX_M_to_be_at_least_1 violation();
        end
        if (MAX_N < 1) begin : PARAM_CHECK_MAX_N
            gemm_output_adapter_requires_MAX_N_to_be_at_least_1 violation();
        end
        if ((MAX_N & (MAX_N - 1)) != 0) begin : PARAM_CHECK_MAX_N_POWER_OF_TWO
            gemm_output_adapter_requires_MAX_N_to_be_a_power_of_two violation();
        end
    endgenerate

    assign c_rd_row = req_addr[ADDR_WIDTH-1:COL_BITS];
    assign c_rd_col = req_addr[COL_BITS-1:0];
    assign c_rd_en  = req_en;
    assign rd_data  = c_rd_data;
    assign rd_valid = c_rd_valid;

endmodule
