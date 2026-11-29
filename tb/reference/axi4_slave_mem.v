// a simple AXI4 slave memory model for testbenches, accepting an address the instant it is offered then responding after a configurable number of extra latency cycles, so tests can prove a master tolerates a slave slower than one cycle, not just the fastest possible case
module axi4_slave_mem #(
    parameter AXI_ADDR_WIDTH = 32,
    parameter AXI_DATA_WIDTH = 32,
    parameter DEPTH          = 256,
    parameter READ_LATENCY   = 2,
    parameter WRITE_LATENCY  = 2,
    parameter WRITE_ACCEPT_LATENCY = 0
) (
    input  wire clk,
    input  wire rst_n,

    input  wire [AXI_ADDR_WIDTH-1:0] s_axi_araddr,
    input  wire                      s_axi_arvalid,
    output reg                       s_axi_arready,
    output reg  [AXI_DATA_WIDTH-1:0] s_axi_rdata,
    output reg  [1:0]                s_axi_rresp,
    output reg                       s_axi_rvalid,
    input  wire                      s_axi_rready,

    input  wire [AXI_ADDR_WIDTH-1:0] s_axi_awaddr,
    input  wire                      s_axi_awvalid,
    output reg                       s_axi_awready,
    input  wire [AXI_DATA_WIDTH-1:0] s_axi_wdata,
    input  wire [(AXI_DATA_WIDTH/8)-1:0] s_axi_wstrb,
    input  wire                      s_axi_wvalid,
    output reg                       s_axi_wready,
    output reg  [1:0]                s_axi_bresp,
    output reg                       s_axi_bvalid,
    input  wire                      s_axi_bready
);

    reg [AXI_DATA_WIDTH-1:0] mem [0:DEPTH-1];

    localparam R_IDLE = 2'd0;
    localparam R_WAIT = 2'd1;
    localparam R_RESP = 2'd2;

    reg [1:0]  rstate;
    reg [15:0] rcnt;
    reg [AXI_ADDR_WIDTH-1:0] raddr_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rstate        <= R_IDLE;
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rresp   <= 2'b00;
        end else begin
            s_axi_arready <= 1'b0;
            case (rstate)
                R_IDLE: if (s_axi_arvalid) begin
                    s_axi_arready <= 1'b1;
                    raddr_r       <= s_axi_araddr;
                    rcnt          <= READ_LATENCY;
                    rstate        <= R_WAIT;
                end
                R_WAIT: begin
                    if (rcnt == 0) begin
                        s_axi_rdata  <= mem[raddr_r];
                        s_axi_rresp  <= 2'b00;
                        s_axi_rvalid <= 1'b1;
                        rstate       <= R_RESP;
                    end else begin
                        rcnt <= rcnt - 16'd1;
                    end
                end
                R_RESP: if (s_axi_rvalid && s_axi_rready) begin
                    s_axi_rvalid <= 1'b0;
                    rstate       <= R_IDLE;
                end
                default: rstate <= R_IDLE;
            endcase
        end
    end

    localparam W_IDLE        = 2'd0;
    localparam W_WAIT_ACCEPT = 2'd3;
    localparam W_WAIT        = 2'd1;
    localparam W_RESP        = 2'd2;

    reg [1:0]  wstate;
    reg [15:0] wcnt;
    reg [15:0] waccept_cnt;
    reg [AXI_ADDR_WIDTH-1:0] waddr_r;
    reg [AXI_DATA_WIDTH-1:0] wdata_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wstate        <= W_IDLE;
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            s_axi_bresp   <= 2'b00;
        end else begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            case (wstate)
                W_IDLE: if (s_axi_awvalid && s_axi_wvalid) begin
                    if (WRITE_ACCEPT_LATENCY == 0) begin
                        s_axi_awready <= 1'b1;
                        s_axi_wready  <= 1'b1;
                        waddr_r       <= s_axi_awaddr;
                        wdata_r       <= s_axi_wdata;
                        wcnt          <= WRITE_LATENCY;
                        wstate        <= W_WAIT;
                    end else begin
                        waccept_cnt <= WRITE_ACCEPT_LATENCY - 16'd1;
                        wstate      <= W_WAIT_ACCEPT;
                    end
                end
                W_WAIT_ACCEPT: begin
                    if (waccept_cnt == 0) begin
                        s_axi_awready <= 1'b1;
                        s_axi_wready  <= 1'b1;
                        waddr_r       <= s_axi_awaddr;
                        wdata_r       <= s_axi_wdata;
                        wcnt          <= WRITE_LATENCY;
                        wstate        <= W_WAIT;
                    end else begin
                        waccept_cnt <= waccept_cnt - 16'd1;
                    end
                end
                W_WAIT: begin
                    if (wcnt == 0) begin
                        mem[waddr_r] <= wdata_r;
                        s_axi_bresp  <= 2'b00;
                        s_axi_bvalid <= 1'b1;
                        wstate       <= W_RESP;
                    end else begin
                        wcnt <= wcnt - 16'd1;
                    end
                end
                W_RESP: if (s_axi_bvalid && s_axi_bready) begin
                    s_axi_bvalid <= 1'b0;
                    wstate       <= W_IDLE;
                end
                default: wstate <= W_IDLE;
            endcase
        end
    end

endmodule
