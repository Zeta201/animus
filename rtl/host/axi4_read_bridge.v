// Adapts a generic memory mapped read port, matching dma_channel's src_en and src_addr convention, into single beat AXI4 read transactions, dma_channel already tolerates a variable latency response on this port since it just waits for rd_valid however many cycles that takes, so no buffering is needed here, unlike the write side.
module axi4_read_bridge #(
    parameter DATA_WIDTH     = 8,
    parameter ADDR_WIDTH     = 8,
    parameter AXI_ADDR_WIDTH = 32,
    parameter AXI_DATA_WIDTH = 32
) (
    input  wire clk,
    input  wire rst_n,

    input  wire                   mem_en,
    input  wire [ADDR_WIDTH-1:0]  mem_addr,
    output reg  [DATA_WIDTH-1:0]  mem_rd_data,
    output reg                    mem_rd_valid,

    output reg  [AXI_ADDR_WIDTH-1:0] m_axi_araddr,
    output reg                       m_axi_arvalid,
    input  wire                      m_axi_arready,
    output wire [7:0]                m_axi_arlen,
    output wire [2:0]                m_axi_arsize,
    output wire [1:0]                m_axi_arburst,
    input  wire [AXI_DATA_WIDTH-1:0] m_axi_rdata,
    input  wire [1:0]                m_axi_rresp,
    input  wire                      m_axi_rlast,
    input  wire                      m_axi_rvalid,
    output reg                       m_axi_rready
);

    localparam ST_IDLE   = 2'd0;
    localparam ST_ARADDR = 2'd1;
    localparam ST_RDATA  = 2'd2;

    generate
        if (DATA_WIDTH < 1) begin : PARAM_CHECK_DATA_WIDTH
            axi4_read_bridge_requires_DATA_WIDTH_to_be_at_least_1 violation();
        end
        if (AXI_DATA_WIDTH < DATA_WIDTH) begin : PARAM_CHECK_AXI_DATA_WIDTH
            axi4_read_bridge_requires_AXI_DATA_WIDTH_to_be_at_least_DATA_WIDTH violation();
        end
    endgenerate

    assign m_axi_arlen   = 8'd0;
    assign m_axi_arsize  = 3'd2;
    assign m_axi_arburst = 2'b01;

    reg [1:0] state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= ST_IDLE;
            m_axi_araddr  <= {AXI_ADDR_WIDTH{1'b0}};
            m_axi_arvalid <= 1'b0;
            m_axi_rready  <= 1'b0;
            mem_rd_data   <= {DATA_WIDTH{1'b0}};
            mem_rd_valid  <= 1'b0;
        end else begin
            mem_rd_valid <= 1'b0;

            case (state)
                ST_IDLE: begin
                    if (mem_en) begin
                        m_axi_araddr  <= {{(AXI_ADDR_WIDTH-ADDR_WIDTH){1'b0}}, mem_addr};
                        m_axi_arvalid <= 1'b1;
                        state <= ST_ARADDR;
                    end
                end

                ST_ARADDR: begin
                    if (m_axi_arvalid && m_axi_arready) begin
                        m_axi_arvalid <= 1'b0;
                        m_axi_rready  <= 1'b1;
                        state <= ST_RDATA;
                    end
                end

                ST_RDATA: begin
                    if (m_axi_rvalid && m_axi_rready) begin
                        mem_rd_data  <= m_axi_rdata[DATA_WIDTH-1:0];
                        mem_rd_valid <= 1'b1;
                        m_axi_rready <= 1'b0;
                        state <= ST_IDLE;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
