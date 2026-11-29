// the whole chip, a host drives every operation through one AXI4-Lite control port and every byte of real data crosses one shared AXI4 port to a single external memory, internally the AXI4-Lite register slave feeds the command processor, which dispatches to three DMA channels, two loading activations and weights straight into gemm_controller's own banked memory through gemm_input_adapter, which turns their fire and forget writes into the retrying protocol that memory's second port actually needs, and one storing gemm_controller's computed result back out through gemm_output_adapter, which turns its row and column indexed read interface into a flat address a DMA channel can walk. all three DMA channels reach external memory through their own AXI4 bridge, arbitrated down onto the one shared port by axi4_interconnect rather than each getting a dedicated memory of its own
module animus_top #(
    parameter ARRAY_ROWS    = 4,
    parameter ARRAY_COLS    = 4,
    parameter ACT_WIDTH     = 8,
    parameter WGT_WIDTH     = 8,
    parameter ACC_WIDTH     = 32,
    parameter K_MAX         = 16,
    parameter MAX_M         = 16,
    parameter MAX_N         = 16,
    parameter MAX_K         = 32,
    parameter DIM_BITS      = 16,
    parameter NUM_BANKS     = 4,
    parameter WR_FIFO_DEPTH = 4,

    parameter CMD_SLOTS        = 4,
    parameter ADDR_WIDTH       = 12,
    parameter MAX_ROW_LEN      = 32,
    parameter MAX_ROWS         = 32,
    parameter MAX_BURST        = 8,

    parameter HOST_ADDR_WIDTH  = 8,
    parameter AXI_ADDR_WIDTH   = 32,
    parameter AXI_DATA_WIDTH   = 32
) (
    input  wire clk,
    input  wire rst_n,

    // host control, every operation this chip performs is issued through this port
    input  wire [HOST_ADDR_WIDTH-1:0] s_axi_awaddr,
    input  wire                       s_axi_awvalid,
    output wire                       s_axi_awready,
    input  wire [31:0]                s_axi_wdata,
    input  wire [3:0]                 s_axi_wstrb,
    input  wire                       s_axi_wvalid,
    output wire                       s_axi_wready,
    output wire [1:0]                 s_axi_bresp,
    output wire                       s_axi_bvalid,
    input  wire                       s_axi_bready,
    input  wire [HOST_ADDR_WIDTH-1:0] s_axi_araddr,
    input  wire                       s_axi_arvalid,
    output wire                       s_axi_arready,
    output wire [31:0]                s_axi_rdata,
    output wire [1:0]                 s_axi_rresp,
    output wire                       s_axi_rvalid,
    input  wire                       s_axi_rready,
    output wire                       irq,

    // the one shared port towards external memory, every DMA channel's traffic is arbitrated down onto this single port
    output wire [AXI_ADDR_WIDTH-1:0] m_axi_araddr,
    output wire                      m_axi_arvalid,
    input  wire                      m_axi_arready,
    input  wire [AXI_DATA_WIDTH-1:0] m_axi_rdata,
    input  wire [1:0]                m_axi_rresp,
    input  wire                      m_axi_rvalid,
    output wire                      m_axi_rready,

    output wire [AXI_ADDR_WIDTH-1:0]     m_axi_awaddr,
    output wire                          m_axi_awvalid,
    input  wire                          m_axi_awready,
    output wire [AXI_DATA_WIDTH-1:0]     m_axi_wdata,
    output wire [(AXI_DATA_WIDTH/8)-1:0] m_axi_wstrb,
    output wire                          m_axi_wvalid,
    input  wire                          m_axi_wready,
    input  wire [1:0]                    m_axi_bresp,
    input  wire                          m_axi_bvalid,
    output wire                          m_axi_bready
);

    localparam ACT_ADDR_WIDTH = $clog2(MAX_M * MAX_K);
    localparam WGT_ADDR_WIDTH = $clog2(MAX_K * MAX_N);
    localparam OUT_ADDR_WIDTH = $clog2(MAX_M * MAX_N);

    wire push_valid, push_ready;
    wire [2:0] push_opcode;
    wire [CMD_SLOTS-1:0] push_depends_mask;
    wire [$clog2(MAX_ROW_LEN+1)-1:0] push_row_len;
    wire [$clog2(MAX_ROWS+1)-1:0] push_row_count;
    wire [ADDR_WIDTH-1:0] push_src_base, push_dst_base, push_src_stride, push_dst_stride;
    wire [$clog2(MAX_BURST+1)-1:0] push_burst_len;
    wire [ADDR_WIDTH-1:0] push_src_depth, push_dst_depth;
    wire [DIM_BITS-1:0] push_matrix_m, push_matrix_n, push_matrix_k;
    wire [$clog2(CMD_SLOTS)-1:0] push_tag;

    wire idle;
    wire [CMD_SLOTS-1:0] done_mask;
    wire error;
    wire [$clog2(CMD_SLOTS)-1:0] error_tag;

    axi4lite_slave_regs #(
        .AXI_ADDR_WIDTH(HOST_ADDR_WIDTH), .CMD_SLOTS(CMD_SLOTS), .ADDR_WIDTH(ADDR_WIDTH),
        .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST), .DIM_BITS(DIM_BITS)
    ) u_regs (
        .clk(clk), .rst_n(rst_n),
        .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
        .push_valid(push_valid), .push_ready(push_ready), .push_opcode(push_opcode),
        .push_depends_mask(push_depends_mask), .push_row_len(push_row_len), .push_row_count(push_row_count),
        .push_src_base(push_src_base), .push_dst_base(push_dst_base),
        .push_src_stride(push_src_stride), .push_dst_stride(push_dst_stride),
        .push_burst_len(push_burst_len), .push_src_depth(push_src_depth), .push_dst_depth(push_dst_depth),
        .push_matrix_m(push_matrix_m), .push_matrix_n(push_matrix_n), .push_matrix_k(push_matrix_k),
        .push_tag(push_tag),
        .idle(idle), .done_mask(done_mask), .error(error), .error_tag(error_tag),
        .irq(irq)
    );

    wire dma0_start, dma1_start, dma2_start, gemm_start;
    wire [$clog2(MAX_ROW_LEN+1)-1:0] dma0_row_len, dma1_row_len, dma2_row_len;
    wire [$clog2(MAX_ROWS+1)-1:0] dma0_row_count, dma1_row_count, dma2_row_count;
    wire [ADDR_WIDTH-1:0] dma0_src_base, dma1_src_base, dma2_src_base;
    wire [ADDR_WIDTH-1:0] dma0_dst_base, dma1_dst_base, dma2_dst_base;
    wire [ADDR_WIDTH-1:0] dma0_src_stride, dma1_src_stride, dma2_src_stride;
    wire [ADDR_WIDTH-1:0] dma0_dst_stride, dma1_dst_stride, dma2_dst_stride;
    wire [$clog2(MAX_BURST+1)-1:0] dma0_burst_len, dma1_burst_len, dma2_burst_len;
    wire [ADDR_WIDTH-1:0] dma0_src_depth, dma1_src_depth, dma2_src_depth;
    wire [ADDR_WIDTH-1:0] dma0_dst_depth, dma1_dst_depth, dma2_dst_depth;
    wire dma0_busy, dma0_done, dma0_error;
    wire dma1_busy, dma1_done, dma1_error;
    wire dma2_busy, dma2_done, dma2_error;
    wire [DIM_BITS-1:0] gemm_matrix_m, gemm_matrix_n, gemm_matrix_k;
    wire gemm_busy, gemm_done, gemm_error;

    command_processor #(
        .CMD_SLOTS(CMD_SLOTS), .ADDR_WIDTH(ADDR_WIDTH),
        .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST), .DIM_BITS(DIM_BITS)
    ) u_cmdproc (
        .clk(clk), .rst_n(rst_n),
        .push_valid(push_valid), .push_ready(push_ready), .push_opcode(push_opcode),
        .push_depends_mask(push_depends_mask), .push_row_len(push_row_len), .push_row_count(push_row_count),
        .push_src_base(push_src_base), .push_dst_base(push_dst_base),
        .push_src_stride(push_src_stride), .push_dst_stride(push_dst_stride),
        .push_burst_len(push_burst_len), .push_src_depth(push_src_depth), .push_dst_depth(push_dst_depth),
        .push_matrix_m(push_matrix_m), .push_matrix_n(push_matrix_n), .push_matrix_k(push_matrix_k),
        .push_tag(push_tag),
        .idle(idle), .done_mask(done_mask), .error(error), .error_tag(error_tag),
        .dma0_start(dma0_start), .dma0_row_len(dma0_row_len), .dma0_row_count(dma0_row_count),
        .dma0_src_base(dma0_src_base), .dma0_dst_base(dma0_dst_base),
        .dma0_src_stride(dma0_src_stride), .dma0_dst_stride(dma0_dst_stride),
        .dma0_burst_len(dma0_burst_len), .dma0_src_depth(dma0_src_depth), .dma0_dst_depth(dma0_dst_depth),
        .dma0_busy(dma0_busy), .dma0_done(dma0_done), .dma0_error(dma0_error),
        .dma1_start(dma1_start), .dma1_row_len(dma1_row_len), .dma1_row_count(dma1_row_count),
        .dma1_src_base(dma1_src_base), .dma1_dst_base(dma1_dst_base),
        .dma1_src_stride(dma1_src_stride), .dma1_dst_stride(dma1_dst_stride),
        .dma1_burst_len(dma1_burst_len), .dma1_src_depth(dma1_src_depth), .dma1_dst_depth(dma1_dst_depth),
        .dma1_busy(dma1_busy), .dma1_done(dma1_done), .dma1_error(dma1_error),
        .dma2_start(dma2_start), .dma2_row_len(dma2_row_len), .dma2_row_count(dma2_row_count),
        .dma2_src_base(dma2_src_base), .dma2_dst_base(dma2_dst_base),
        .dma2_src_stride(dma2_src_stride), .dma2_dst_stride(dma2_dst_stride),
        .dma2_burst_len(dma2_burst_len), .dma2_src_depth(dma2_src_depth), .dma2_dst_depth(dma2_dst_depth),
        .dma2_busy(dma2_busy), .dma2_done(dma2_done), .dma2_error(dma2_error),
        .gemm_start(gemm_start), .gemm_matrix_m(gemm_matrix_m), .gemm_matrix_n(gemm_matrix_n), .gemm_matrix_k(gemm_matrix_k),
        .gemm_busy(gemm_busy), .gemm_done(gemm_done), .gemm_error(gemm_error)
    );

    // channel 0, load activations, external memory through a read bridge, straight into gemm_controller's own banked memory through the retrying input adapter
    wire dma0_src_en; wire [ADDR_WIDTH-1:0] dma0_src_addr;
    wire [ACT_WIDTH-1:0] dma0_src_rd_data; wire dma0_src_rd_valid;
    wire dma0_dst_en, dma0_dst_we; wire [ADDR_WIDTH-1:0] dma0_dst_addr; wire [ACT_WIDTH-1:0] dma0_dst_wr_data;

    dma_channel #(.DATA_WIDTH(ACT_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST)) u_dma_act (
        .clk(clk), .rst_n(rst_n),
        .start(dma0_start), .row_len(dma0_row_len), .row_count(dma0_row_count),
        .src_base(dma0_src_base), .dst_base(dma0_dst_base),
        .src_stride(dma0_src_stride), .dst_stride(dma0_dst_stride),
        .burst_len(dma0_burst_len), .src_depth(dma0_src_depth), .dst_depth(dma0_dst_depth),
        .busy(dma0_busy), .done(dma0_done), .error(dma0_error), .error_code(),
        .bus_req(), .bus_gnt(1'b1),
        .src_en(dma0_src_en), .src_addr(dma0_src_addr), .src_rd_data(dma0_src_rd_data), .src_rd_valid(dma0_src_rd_valid),
        .dst_en(dma0_dst_en), .dst_we(dma0_dst_we), .dst_addr(dma0_dst_addr), .dst_wr_data(dma0_dst_wr_data)
    );

    wire [AXI_ADDR_WIDTH-1:0] rb_act_araddr; wire rb_act_arvalid, rb_act_arready;
    wire [AXI_DATA_WIDTH-1:0] rb_act_rdata; wire [1:0] rb_act_rresp; wire rb_act_rvalid, rb_act_rready;

    axi4_read_bridge #(.DATA_WIDTH(ACT_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH)) u_rbridge_act (
        .clk(clk), .rst_n(rst_n),
        .mem_en(dma0_src_en), .mem_addr(dma0_src_addr), .mem_rd_data(dma0_src_rd_data), .mem_rd_valid(dma0_src_rd_valid),
        .m_axi_araddr(rb_act_araddr), .m_axi_arvalid(rb_act_arvalid), .m_axi_arready(rb_act_arready),
        .m_axi_arlen(), .m_axi_arsize(), .m_axi_arburst(),
        .m_axi_rdata(rb_act_rdata), .m_axi_rresp(rb_act_rresp), .m_axi_rlast(1'b1), .m_axi_rvalid(rb_act_rvalid), .m_axi_rready(rb_act_rready)
    );

    wire act_overflow;
    wire act_req_en, act_req_we; wire [ACT_ADDR_WIDTH-1:0] act_req_addr; wire [ACT_WIDTH-1:0] act_req_wr_data;
    wire ext_act_stall;

    gemm_input_adapter #(.DATA_WIDTH(ACT_WIDTH), .ADDR_WIDTH(ACT_ADDR_WIDTH), .FIFO_DEPTH(WR_FIFO_DEPTH)) u_act_in_adapter (
        .clk(clk), .rst_n(rst_n),
        .mem_en(dma0_dst_en), .mem_we(dma0_dst_we), .mem_addr(dma0_dst_addr[ACT_ADDR_WIDTH-1:0]), .mem_wr_data(dma0_dst_wr_data), .overflow(act_overflow),
        .req_en(act_req_en), .req_we(act_req_we), .req_addr(act_req_addr), .req_wr_data(act_req_wr_data), .req_stall(ext_act_stall)
    );

    // channel 1, load weights, the same shape as channel 0
    wire dma1_src_en; wire [ADDR_WIDTH-1:0] dma1_src_addr;
    wire [WGT_WIDTH-1:0] dma1_src_rd_data; wire dma1_src_rd_valid;
    wire dma1_dst_en, dma1_dst_we; wire [ADDR_WIDTH-1:0] dma1_dst_addr; wire [WGT_WIDTH-1:0] dma1_dst_wr_data;

    dma_channel #(.DATA_WIDTH(WGT_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST)) u_dma_wgt (
        .clk(clk), .rst_n(rst_n),
        .start(dma1_start), .row_len(dma1_row_len), .row_count(dma1_row_count),
        .src_base(dma1_src_base), .dst_base(dma1_dst_base),
        .src_stride(dma1_src_stride), .dst_stride(dma1_dst_stride),
        .burst_len(dma1_burst_len), .src_depth(dma1_src_depth), .dst_depth(dma1_dst_depth),
        .busy(dma1_busy), .done(dma1_done), .error(dma1_error), .error_code(),
        .bus_req(), .bus_gnt(1'b1),
        .src_en(dma1_src_en), .src_addr(dma1_src_addr), .src_rd_data(dma1_src_rd_data), .src_rd_valid(dma1_src_rd_valid),
        .dst_en(dma1_dst_en), .dst_we(dma1_dst_we), .dst_addr(dma1_dst_addr), .dst_wr_data(dma1_dst_wr_data)
    );

    wire [AXI_ADDR_WIDTH-1:0] rb_wgt_araddr; wire rb_wgt_arvalid, rb_wgt_arready;
    wire [AXI_DATA_WIDTH-1:0] rb_wgt_rdata; wire [1:0] rb_wgt_rresp; wire rb_wgt_rvalid, rb_wgt_rready;

    axi4_read_bridge #(.DATA_WIDTH(WGT_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH)) u_rbridge_wgt (
        .clk(clk), .rst_n(rst_n),
        .mem_en(dma1_src_en), .mem_addr(dma1_src_addr), .mem_rd_data(dma1_src_rd_data), .mem_rd_valid(dma1_src_rd_valid),
        .m_axi_araddr(rb_wgt_araddr), .m_axi_arvalid(rb_wgt_arvalid), .m_axi_arready(rb_wgt_arready),
        .m_axi_arlen(), .m_axi_arsize(), .m_axi_arburst(),
        .m_axi_rdata(rb_wgt_rdata), .m_axi_rresp(rb_wgt_rresp), .m_axi_rlast(1'b1), .m_axi_rvalid(rb_wgt_rvalid), .m_axi_rready(rb_wgt_rready)
    );

    wire wgt_overflow;
    wire wgt_req_en, wgt_req_we; wire [WGT_ADDR_WIDTH-1:0] wgt_req_addr; wire [WGT_WIDTH-1:0] wgt_req_wr_data;
    wire ext_wgt_stall;

    gemm_input_adapter #(.DATA_WIDTH(WGT_WIDTH), .ADDR_WIDTH(WGT_ADDR_WIDTH), .FIFO_DEPTH(WR_FIFO_DEPTH)) u_wgt_in_adapter (
        .clk(clk), .rst_n(rst_n),
        .mem_en(dma1_dst_en), .mem_we(dma1_dst_we), .mem_addr(dma1_dst_addr[WGT_ADDR_WIDTH-1:0]), .mem_wr_data(dma1_dst_wr_data), .overflow(wgt_overflow),
        .req_en(wgt_req_en), .req_we(wgt_req_we), .req_addr(wgt_req_addr), .req_wr_data(wgt_req_wr_data), .req_stall(ext_wgt_stall)
    );

    // channel 2, store output, gemm_controller's own computed result through the output adapter, out through a write bridge to external memory
    wire dma2_src_en; wire [ADDR_WIDTH-1:0] dma2_src_addr;
    wire [ACC_WIDTH-1:0] dma2_src_rd_data; wire dma2_src_rd_valid;
    wire dma2_dst_en, dma2_dst_we; wire [ADDR_WIDTH-1:0] dma2_dst_addr; wire [ACC_WIDTH-1:0] dma2_dst_wr_data;

    dma_channel #(.DATA_WIDTH(ACC_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST)) u_dma_store (
        .clk(clk), .rst_n(rst_n),
        .start(dma2_start), .row_len(dma2_row_len), .row_count(dma2_row_count),
        .src_base(dma2_src_base), .dst_base(dma2_dst_base),
        .src_stride(dma2_src_stride), .dst_stride(dma2_dst_stride),
        .burst_len(dma2_burst_len), .src_depth(dma2_src_depth), .dst_depth(dma2_dst_depth),
        .busy(dma2_busy), .done(dma2_done), .error(dma2_error), .error_code(),
        .bus_req(), .bus_gnt(1'b1),
        .src_en(dma2_src_en), .src_addr(dma2_src_addr), .src_rd_data(dma2_src_rd_data), .src_rd_valid(dma2_src_rd_valid),
        .dst_en(dma2_dst_en), .dst_we(dma2_dst_we), .dst_addr(dma2_dst_addr), .dst_wr_data(dma2_dst_wr_data)
    );

    wire [$clog2(MAX_M)-1:0] out_c_rd_row;
    wire [$clog2(MAX_N)-1:0] out_c_rd_col;
    wire out_c_rd_en;
    wire signed [ACC_WIDTH-1:0] gemm_c_rd_data;
    wire gemm_c_rd_valid;

    gemm_output_adapter #(.ACC_WIDTH(ACC_WIDTH), .MAX_M(MAX_M), .MAX_N(MAX_N)) u_out_adapter (
        .req_en(dma2_src_en), .req_addr(dma2_src_addr[OUT_ADDR_WIDTH-1:0]), .rd_data(dma2_src_rd_data), .rd_valid(dma2_src_rd_valid),
        .c_rd_row(out_c_rd_row), .c_rd_col(out_c_rd_col), .c_rd_en(out_c_rd_en),
        .c_rd_data(gemm_c_rd_data), .c_rd_valid(gemm_c_rd_valid)
    );

    wire [AXI_ADDR_WIDTH-1:0] wb_store_awaddr; wire wb_store_awvalid, wb_store_awready;
    wire [AXI_DATA_WIDTH-1:0] wb_store_wdata; wire [(AXI_DATA_WIDTH/8)-1:0] wb_store_wstrb; wire wb_store_wvalid, wb_store_wready;
    wire [1:0] wb_store_bresp; wire wb_store_bvalid, wb_store_bready;
    wire store_overflow;

    axi4_write_bridge #(.DATA_WIDTH(ACC_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH), .FIFO_DEPTH(WR_FIFO_DEPTH)) u_wbridge_store (
        .clk(clk), .rst_n(rst_n),
        .mem_en(dma2_dst_en), .mem_we(dma2_dst_we), .mem_addr(dma2_dst_addr), .mem_wr_data(dma2_dst_wr_data), .overflow(store_overflow),
        .m_axi_awaddr(wb_store_awaddr), .m_axi_awvalid(wb_store_awvalid), .m_axi_awready(wb_store_awready),
        .m_axi_awlen(), .m_axi_awsize(), .m_axi_awburst(),
        .m_axi_wdata(wb_store_wdata), .m_axi_wstrb(wb_store_wstrb), .m_axi_wlast(), .m_axi_wvalid(wb_store_wvalid), .m_axi_wready(wb_store_wready),
        .m_axi_bresp(wb_store_bresp), .m_axi_bvalid(wb_store_bvalid), .m_axi_bready(wb_store_bready)
    );

    // every dma channel's axi4 traffic is arbitrated down onto the one shared external memory port exposed at this chip's boundary, rather than each getting a dedicated memory of its own
    axi4_interconnect #(
        .NUM_READ_MASTERS(2), .NUM_WRITE_MASTERS(1),
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH)
    ) u_interconnect (
        .clk(clk), .rst_n(rst_n),
        .s_axi_araddr_flat({rb_wgt_araddr, rb_act_araddr}),
        .s_axi_arvalid_flat({rb_wgt_arvalid, rb_act_arvalid}),
        .s_axi_arready_flat({rb_wgt_arready, rb_act_arready}),
        .s_axi_rdata_flat({rb_wgt_rdata, rb_act_rdata}),
        .s_axi_rresp_flat({rb_wgt_rresp, rb_act_rresp}),
        .s_axi_rvalid_flat({rb_wgt_rvalid, rb_act_rvalid}),
        .s_axi_rready_flat({rb_wgt_rready, rb_act_rready}),
        .s_axi_awaddr_flat(wb_store_awaddr),
        .s_axi_awvalid_flat(wb_store_awvalid),
        .s_axi_awready_flat(wb_store_awready),
        .s_axi_wdata_flat(wb_store_wdata),
        .s_axi_wstrb_flat(wb_store_wstrb),
        .s_axi_wvalid_flat(wb_store_wvalid),
        .s_axi_wready_flat(wb_store_wready),
        .s_axi_bresp_flat(wb_store_bresp),
        .s_axi_bvalid_flat(wb_store_bvalid),
        .s_axi_bready_flat(wb_store_bready),
        .m_axi_araddr(m_axi_araddr), .m_axi_arvalid(m_axi_arvalid), .m_axi_arready(m_axi_arready),
        .m_axi_rdata(m_axi_rdata), .m_axi_rresp(m_axi_rresp), .m_axi_rvalid(m_axi_rvalid), .m_axi_rready(m_axi_rready),
        .m_axi_awaddr(m_axi_awaddr), .m_axi_awvalid(m_axi_awvalid), .m_axi_awready(m_axi_awready),
        .m_axi_wdata(m_axi_wdata), .m_axi_wstrb(m_axi_wstrb), .m_axi_wvalid(m_axi_wvalid), .m_axi_wready(m_axi_wready),
        .m_axi_bresp(m_axi_bresp), .m_axi_bvalid(m_axi_bvalid), .m_axi_bready(m_axi_bready)
    );

    gemm_controller #(
        .ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS), .ACT_WIDTH(ACT_WIDTH), .WGT_WIDTH(WGT_WIDTH), .ACC_WIDTH(ACC_WIDTH),
        .K_MAX(K_MAX), .MAX_M(MAX_M), .MAX_N(MAX_N), .MAX_K(MAX_K), .DIM_BITS(DIM_BITS),
        .NUM_BANKS(NUM_BANKS), .WR_FIFO_DEPTH(WR_FIFO_DEPTH)
    ) u_gemm (
        .clk(clk), .rst_n(rst_n),
        .start(gemm_start), .matrix_m(gemm_matrix_m), .matrix_n(gemm_matrix_n), .matrix_k(gemm_matrix_k),
        .a_wr_en(1'b0), .a_wr_row({$clog2(MAX_M){1'b0}}), .a_wr_k({$clog2(MAX_K){1'b0}}), .a_wr_data({ACT_WIDTH{1'b0}}),
        .b_wr_en(1'b0), .b_wr_k({$clog2(MAX_K){1'b0}}), .b_wr_col({$clog2(MAX_N){1'b0}}), .b_wr_data({WGT_WIDTH{1'b0}}),
        .busy(gemm_busy), .done(gemm_done), .error(gemm_error), .error_code(),
        .c_rd_row(out_c_rd_row), .c_rd_col(out_c_rd_col), .c_rd_en(out_c_rd_en),
        .c_rd_data(gemm_c_rd_data), .c_rd_valid(gemm_c_rd_valid),
        .ext_act_req_en(act_req_en), .ext_act_req_we(act_req_we), .ext_act_req_addr(act_req_addr),
        .ext_act_req_wr_data(act_req_wr_data), .ext_act_rd_data(), .ext_act_rd_valid(), .ext_act_stall(ext_act_stall),
        .ext_wgt_req_en(wgt_req_en), .ext_wgt_req_we(wgt_req_we), .ext_wgt_req_addr(wgt_req_addr),
        .ext_wgt_req_wr_data(wgt_req_wr_data), .ext_wgt_rd_data(), .ext_wgt_rd_valid(), .ext_wgt_stall(ext_wgt_stall)
    );

endmodule
