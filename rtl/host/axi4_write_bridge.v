// adapts a generic memory mapped write port, matching dma_channel's dst_en, dst_we and dst_wr_data convention, into single beat AXI4 write transactions. dma_channel fires a write and immediately moves on with no backpressure of its own, but a real AXI4 slave can take several cycles to accept an address and several more to respond, so a request_fifo queues each write the instant it is asserted and the drain state machine issues the actual AXI4 transaction at whatever pace the slave allows
module axi4_write_bridge #(
    parameter DATA_WIDTH     = 8,
    parameter ADDR_WIDTH     = 8,
    parameter AXI_ADDR_WIDTH = 32,
    parameter AXI_DATA_WIDTH = 32,
    parameter FIFO_DEPTH     = 4
) (
    input  wire clk,
    input  wire rst_n,

    input  wire                   mem_en,
    input  wire                   mem_we,
    input  wire [ADDR_WIDTH-1:0]  mem_addr,
    input  wire [DATA_WIDTH-1:0]  mem_wr_data,
    output wire                   overflow,

    output reg  [AXI_ADDR_WIDTH-1:0] m_axi_awaddr,
    output reg                       m_axi_awvalid,
    input  wire                      m_axi_awready,
    output wire [7:0]                m_axi_awlen,
    output wire [2:0]                m_axi_awsize,
    output wire [1:0]                m_axi_awburst,
    output reg  [AXI_DATA_WIDTH-1:0] m_axi_wdata,
    output wire [(AXI_DATA_WIDTH/8)-1:0] m_axi_wstrb,
    output wire                      m_axi_wlast,
    output reg                       m_axi_wvalid,
    input  wire                      m_axi_wready,
    input  wire [1:0]                m_axi_bresp,
    input  wire                      m_axi_bvalid,
    output reg                       m_axi_bready
);

    localparam ST_IDLE  = 2'd0;
    localparam ST_ADDR  = 2'd1;
    localparam ST_RESP  = 2'd2;

    generate
        if (DATA_WIDTH < 1) begin : PARAM_CHECK_DATA_WIDTH
            axi4_write_bridge_requires_DATA_WIDTH_to_be_at_least_1 violation();
        end
        if (AXI_DATA_WIDTH < DATA_WIDTH) begin : PARAM_CHECK_AXI_DATA_WIDTH
            axi4_write_bridge_requires_AXI_DATA_WIDTH_to_be_at_least_DATA_WIDTH violation();
        end
        if (FIFO_DEPTH < 1) begin : PARAM_CHECK_FIFO_DEPTH
            axi4_write_bridge_requires_FIFO_DEPTH_to_be_at_least_1 violation();
        end
    endgenerate

    assign m_axi_awlen   = 8'd0;
    assign m_axi_awsize  = 3'd2;
    assign m_axi_awburst = 2'b01;
    assign m_axi_wstrb   = {(AXI_DATA_WIDTH/8){1'b1}};
    assign m_axi_wlast   = 1'b1;

    wire fifo_wr_ready, fifo_rd_valid;
    wire [ADDR_WIDTH+DATA_WIDTH-1:0] fifo_rd_data;
    reg  fifo_rd_ready;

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
        .rd_ready (fifo_rd_ready),
        .full     (),
        .empty    (),
        .count    ()
    );

    reg [1:0] state;
    reg aw_done, w_done;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= ST_IDLE;
            m_axi_awaddr  <= {AXI_ADDR_WIDTH{1'b0}};
            m_axi_awvalid <= 1'b0;
            m_axi_wdata   <= {AXI_DATA_WIDTH{1'b0}};
            m_axi_wvalid  <= 1'b0;
            m_axi_bready  <= 1'b0;
            fifo_rd_ready <= 1'b0;
            aw_done       <= 1'b0;
            w_done        <= 1'b0;
        end else begin
            fifo_rd_ready <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (fifo_rd_valid) begin
                        m_axi_awaddr  <= {{(AXI_ADDR_WIDTH-ADDR_WIDTH){1'b0}}, fifo_rd_data[ADDR_WIDTH+DATA_WIDTH-1:DATA_WIDTH]};
                        m_axi_wdata   <= {{(AXI_DATA_WIDTH-DATA_WIDTH){1'b0}}, fifo_rd_data[DATA_WIDTH-1:0]};
                        m_axi_awvalid <= 1'b1;
                        m_axi_wvalid  <= 1'b1;
                        aw_done       <= 1'b0;
                        w_done        <= 1'b0;
                        state <= ST_ADDR;
                    end
                end

                ST_ADDR: begin
                    if (m_axi_awvalid && m_axi_awready) begin
                        m_axi_awvalid <= 1'b0;
                        aw_done       <= 1'b1;
                    end
                    if (m_axi_wvalid && m_axi_wready) begin
                        m_axi_wvalid <= 1'b0;
                        w_done       <= 1'b1;
                    end
                    if ((aw_done || (m_axi_awvalid && m_axi_awready)) && (w_done || (m_axi_wvalid && m_axi_wready))) begin
                        m_axi_bready  <= 1'b1;
                        fifo_rd_ready <= 1'b1;
                        state <= ST_RESP;
                    end
                end

                ST_RESP: begin
                    if (m_axi_bvalid && m_axi_bready) begin
                        m_axi_bready <= 1'b0;
                        state <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
