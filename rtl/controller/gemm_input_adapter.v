// Adapts dma_channel's fire and forget writes into the stall and retry protocol ext_act_req and ext_wgt_req actually require, queuing each write in a request_fifo and retrying against the bank's stall output until accepted.
module gemm_input_adapter #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 9,
    parameter FIFO_DEPTH = 4
) (
    input  wire clk,
    input  wire rst_n,

    input  wire                  mem_en,
    input  wire                  mem_we,
    input  wire [ADDR_WIDTH-1:0] mem_addr,
    input  wire [DATA_WIDTH-1:0] mem_wr_data,
    output wire                  overflow,

    output wire                  req_en,
    output wire                  req_we,
    output wire [ADDR_WIDTH-1:0] req_addr,
    output wire [DATA_WIDTH-1:0] req_wr_data,
    input  wire                  req_stall
);

    generate
        if (DATA_WIDTH < 1) begin : PARAM_CHECK_DATA_WIDTH
            gemm_input_adapter_requires_DATA_WIDTH_to_be_at_least_1 violation();
        end
        if (ADDR_WIDTH < 1) begin : PARAM_CHECK_ADDR_WIDTH
            gemm_input_adapter_requires_ADDR_WIDTH_to_be_at_least_1 violation();
        end
        if (FIFO_DEPTH < 1) begin : PARAM_CHECK_FIFO_DEPTH
            gemm_input_adapter_requires_FIFO_DEPTH_to_be_at_least_1 violation();
        end
    endgenerate

    wire fifo_wr_ready, fifo_rd_valid;
    wire [ADDR_WIDTH+DATA_WIDTH-1:0] fifo_rd_data;
    wire issue_success;

    wire fifo_push_valid = mem_en && mem_we;
    assign overflow = fifo_push_valid && !fifo_wr_ready;

    request_fifo #(
        .DATA_WIDTH (ADDR_WIDTH + DATA_WIDTH),
        .DEPTH      (FIFO_DEPTH)
    ) u_fifo (
        .clk      (clk),
        .rst_n    (rst_n),
        .wr_valid (fifo_push_valid),
        .wr_data  ({mem_addr, mem_wr_data}),
        .wr_ready (fifo_wr_ready),
        .rd_valid (fifo_rd_valid),
        .rd_data  (fifo_rd_data),
        .rd_ready (issue_success),
        .full     (),
        .empty    (),
        .count    ()
    );

    wire issue       = fifo_rd_valid;
    assign req_en      = issue;
    assign req_we      = issue;
    assign req_addr    = fifo_rd_data[ADDR_WIDTH+DATA_WIDTH-1:DATA_WIDTH];
    assign req_wr_data = fifo_rd_data[DATA_WIDTH-1:0];

    reg issuing_prev;
    assign issue_success = issuing_prev && !req_stall;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            issuing_prev <= 1'b0;
        end else begin
            issuing_prev <= issue;
        end
    end

endmodule
