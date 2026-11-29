// arbitrates any number of AXI4 read masters and any number of AXI4 write masters down onto one shared AXI4 slave port, so several DMA channels reaching toward external memory through their own bridges can land on one real memory instance instead of each needing a dedicated one. read and write arbitration are fully independent, mirroring how axi4_slave_mem itself runs its read and write state machines independently, and each side picks its next master with dma_arbiter.v's existing round robin logic rather than a fresh arbiter. single beat only, matching every bridge and slave model in this generation, no arlen, arsize or arburst handling since axi4_slave_mem does not expose any
module axi4_interconnect #(
    parameter NUM_READ_MASTERS  = 2,
    parameter NUM_WRITE_MASTERS = 1,
    parameter AXI_ADDR_WIDTH    = 32,
    parameter AXI_DATA_WIDTH    = 32
) (
    input  wire clk,
    input  wire rst_n,

    input  wire [NUM_READ_MASTERS*AXI_ADDR_WIDTH-1:0] s_axi_araddr_flat,
    input  wire [NUM_READ_MASTERS-1:0]                s_axi_arvalid_flat,
    output wire [NUM_READ_MASTERS-1:0]                s_axi_arready_flat,
    output wire [NUM_READ_MASTERS*AXI_DATA_WIDTH-1:0] s_axi_rdata_flat,
    output wire [NUM_READ_MASTERS*2-1:0]              s_axi_rresp_flat,
    output wire [NUM_READ_MASTERS-1:0]                s_axi_rvalid_flat,
    input  wire [NUM_READ_MASTERS-1:0]                s_axi_rready_flat,

    input  wire [NUM_WRITE_MASTERS*AXI_ADDR_WIDTH-1:0]     s_axi_awaddr_flat,
    input  wire [NUM_WRITE_MASTERS-1:0]                    s_axi_awvalid_flat,
    output wire [NUM_WRITE_MASTERS-1:0]                    s_axi_awready_flat,
    input  wire [NUM_WRITE_MASTERS*AXI_DATA_WIDTH-1:0]     s_axi_wdata_flat,
    input  wire [NUM_WRITE_MASTERS*(AXI_DATA_WIDTH/8)-1:0] s_axi_wstrb_flat,
    input  wire [NUM_WRITE_MASTERS-1:0]                    s_axi_wvalid_flat,
    output wire [NUM_WRITE_MASTERS-1:0]                    s_axi_wready_flat,
    output wire [NUM_WRITE_MASTERS*2-1:0]                  s_axi_bresp_flat,
    output wire [NUM_WRITE_MASTERS-1:0]                    s_axi_bvalid_flat,
    input  wire [NUM_WRITE_MASTERS-1:0]                    s_axi_bready_flat,

    output reg  [AXI_ADDR_WIDTH-1:0] m_axi_araddr,
    output reg                       m_axi_arvalid,
    input  wire                      m_axi_arready,
    input  wire [AXI_DATA_WIDTH-1:0] m_axi_rdata,
    input  wire [1:0]                m_axi_rresp,
    input  wire                      m_axi_rvalid,
    output reg                       m_axi_rready,

    output reg  [AXI_ADDR_WIDTH-1:0]     m_axi_awaddr,
    output reg                           m_axi_awvalid,
    input  wire                          m_axi_awready,
    output reg  [AXI_DATA_WIDTH-1:0]     m_axi_wdata,
    output reg  [(AXI_DATA_WIDTH/8)-1:0] m_axi_wstrb,
    output reg                           m_axi_wvalid,
    input  wire                          m_axi_wready,
    input  wire [1:0]                    m_axi_bresp,
    input  wire                          m_axi_bvalid,
    output reg                           m_axi_bready
);

    generate
        if (NUM_READ_MASTERS < 1) begin : PARAM_CHECK_NUM_READ_MASTERS
            axi4_interconnect_requires_NUM_READ_MASTERS_to_be_at_least_1 violation();
        end
        if (NUM_WRITE_MASTERS < 1) begin : PARAM_CHECK_NUM_WRITE_MASTERS
            axi4_interconnect_requires_NUM_WRITE_MASTERS_to_be_at_least_1 violation();
        end
    endgenerate

    localparam R_PTR_BITS = (NUM_READ_MASTERS  > 1) ? $clog2(NUM_READ_MASTERS)  : 1;
    localparam W_PTR_BITS = (NUM_WRITE_MASTERS > 1) ? $clog2(NUM_WRITE_MASTERS) : 1;

    function automatic [R_PTR_BITS-1:0] f_rd_idx;
        input [NUM_READ_MASTERS-1:0] g;
        integer i;
        begin
            f_rd_idx = {R_PTR_BITS{1'b0}};
            for (i = 0; i < NUM_READ_MASTERS; i = i + 1) if (g[i]) f_rd_idx = i[R_PTR_BITS-1:0];
        end
    endfunction

    function automatic [W_PTR_BITS-1:0] f_wr_idx;
        input [NUM_WRITE_MASTERS-1:0] g;
        integer i;
        begin
            f_wr_idx = {W_PTR_BITS{1'b0}};
            for (i = 0; i < NUM_WRITE_MASTERS; i = i + 1) if (g[i]) f_wr_idx = i[W_PTR_BITS-1:0];
        end
    endfunction

    localparam R_IDLE   = 2'd0;
    localparam R_ARADDR = 2'd1;
    localparam R_RDATA  = 2'd2;

    reg [1:0] rstate;
    reg [R_PTR_BITS-1:0] active_rd;

    wire [NUM_READ_MASTERS-1:0] rd_req = (rstate == R_IDLE) ? s_axi_arvalid_flat : {NUM_READ_MASTERS{1'b0}};
    wire [NUM_READ_MASTERS-1:0] rd_grant;

    dma_arbiter #(.NUM_REQ(NUM_READ_MASTERS)) u_rd_arb (
        .clk   (clk),
        .rst_n (rst_n),
        .req   (rd_req),
        .grant (rd_grant)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rstate        <= R_IDLE;
            m_axi_araddr  <= {AXI_ADDR_WIDTH{1'b0}};
            m_axi_arvalid <= 1'b0;
            m_axi_rready  <= 1'b0;
            active_rd     <= {R_PTR_BITS{1'b0}};
        end else begin
            case (rstate)
                R_IDLE: begin
                    m_axi_arvalid <= 1'b0;
                    if (|rd_grant) begin
                        active_rd     <= f_rd_idx(rd_grant);
                        m_axi_araddr  <= s_axi_araddr_flat[f_rd_idx(rd_grant)*AXI_ADDR_WIDTH +: AXI_ADDR_WIDTH];
                        m_axi_arvalid <= 1'b1;
                        rstate        <= R_ARADDR;
                    end
                end

                R_ARADDR: begin
                    if (m_axi_arvalid && m_axi_arready) begin
                        m_axi_arvalid <= 1'b0;
                        m_axi_rready  <= 1'b1;
                        rstate        <= R_RDATA;
                    end
                end

                R_RDATA: begin
                    if (m_axi_rvalid && m_axi_rready) begin
                        m_axi_rready <= 1'b0;
                        rstate       <= R_IDLE;
                    end
                end

                default: rstate <= R_IDLE;
            endcase
        end
    end

    genvar gr;
    generate
        for (gr = 0; gr < NUM_READ_MASTERS; gr = gr + 1) begin : RD_DEMUX
            assign s_axi_arready_flat[gr] = (rstate == R_ARADDR) && (active_rd == gr) && m_axi_arvalid && m_axi_arready;
            assign s_axi_rvalid_flat[gr]  = (rstate == R_RDATA)  && (active_rd == gr) && m_axi_rvalid;
            assign s_axi_rdata_flat[gr*AXI_DATA_WIDTH +: AXI_DATA_WIDTH] = m_axi_rdata;
            assign s_axi_rresp_flat[gr*2 +: 2] = m_axi_rresp;
        end
    endgenerate

    localparam W_IDLE = 2'd0;
    localparam W_ADDR = 2'd1;
    localparam W_RESP = 2'd2;

    reg [1:0] wstate;
    reg [W_PTR_BITS-1:0] active_wr;
    reg aw_done, w_done;

    wire [NUM_WRITE_MASTERS-1:0] wr_req = (wstate == W_IDLE) ? s_axi_awvalid_flat : {NUM_WRITE_MASTERS{1'b0}};
    wire [NUM_WRITE_MASTERS-1:0] wr_grant;

    dma_arbiter #(.NUM_REQ(NUM_WRITE_MASTERS)) u_wr_arb (
        .clk   (clk),
        .rst_n (rst_n),
        .req   (wr_req),
        .grant (wr_grant)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wstate        <= W_IDLE;
            m_axi_awaddr  <= {AXI_ADDR_WIDTH{1'b0}};
            m_axi_awvalid <= 1'b0;
            m_axi_wdata   <= {AXI_DATA_WIDTH{1'b0}};
            m_axi_wstrb   <= {(AXI_DATA_WIDTH/8){1'b0}};
            m_axi_wvalid  <= 1'b0;
            m_axi_bready  <= 1'b0;
            active_wr     <= {W_PTR_BITS{1'b0}};
            aw_done       <= 1'b0;
            w_done        <= 1'b0;
        end else begin
            case (wstate)
                W_IDLE: begin
                    m_axi_awvalid <= 1'b0;
                    m_axi_wvalid  <= 1'b0;
                    if (|wr_grant) begin
                        active_wr     <= f_wr_idx(wr_grant);
                        m_axi_awaddr  <= s_axi_awaddr_flat[f_wr_idx(wr_grant)*AXI_ADDR_WIDTH +: AXI_ADDR_WIDTH];
                        m_axi_awvalid <= 1'b1;
                        m_axi_wdata   <= s_axi_wdata_flat[f_wr_idx(wr_grant)*AXI_DATA_WIDTH +: AXI_DATA_WIDTH];
                        m_axi_wstrb   <= s_axi_wstrb_flat[f_wr_idx(wr_grant)*(AXI_DATA_WIDTH/8) +: (AXI_DATA_WIDTH/8)];
                        m_axi_wvalid  <= 1'b1;
                        aw_done       <= 1'b0;
                        w_done        <= 1'b0;
                        wstate        <= W_ADDR;
                    end
                end

                W_ADDR: begin
                    if (m_axi_awvalid && m_axi_awready) begin
                        m_axi_awvalid <= 1'b0;
                        aw_done       <= 1'b1;
                    end
                    if (m_axi_wvalid && m_axi_wready) begin
                        m_axi_wvalid <= 1'b0;
                        w_done       <= 1'b1;
                    end
                    if ((aw_done || (m_axi_awvalid && m_axi_awready)) && (w_done || (m_axi_wvalid && m_axi_wready))) begin
                        m_axi_bready <= 1'b1;
                        wstate       <= W_RESP;
                    end
                end

                W_RESP: begin
                    if (m_axi_bvalid && m_axi_bready) begin
                        m_axi_bready <= 1'b0;
                        wstate       <= W_IDLE;
                    end
                end

                default: wstate <= W_IDLE;
            endcase
        end
    end

    genvar gw;
    generate
        for (gw = 0; gw < NUM_WRITE_MASTERS; gw = gw + 1) begin : WR_DEMUX
            assign s_axi_awready_flat[gw] = (wstate == W_ADDR) && (active_wr == gw) && m_axi_awvalid && m_axi_awready;
            assign s_axi_wready_flat[gw]  = (wstate == W_ADDR) && (active_wr == gw) && m_axi_wvalid  && m_axi_wready;
            assign s_axi_bvalid_flat[gw]  = (wstate == W_RESP) && (active_wr == gw) && m_axi_bvalid;
            assign s_axi_bresp_flat[gw*2 +: 2] = m_axi_bresp;
        end
    endgenerate

endmodule
