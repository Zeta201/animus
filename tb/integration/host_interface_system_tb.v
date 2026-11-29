`timescale 1ns/1ps

// Drives the entire accelerator stack purely through AXI4 Lite register writes to axi4lite_slave_regs.v, which feeds command_processor.v, which dispatches to three real dma_channel instances reaching real external memory through axi4_read_bridge and axi4_write_bridge, and to a real gemm_controller. Each bridge gets its own dedicated external memory in this test rather than one shared memory arbitrated across three masters, a real system would need an AXI4 interconnect for that, reasonable follow on work, not part of this generation. gemm_controller's own row and column indexed host interface still cannot be reached through a flat addressed DMA port, the same documented limitation from the command processor generation, so it is fed directly here too.
module host_interface_system_tb;

    localparam AXI_ADDR_WIDTH = 8;
    localparam CMD_SLOTS      = 4;
    localparam ADDR_WIDTH     = 8;
    localparam MAX_ROW_LEN    = 64;
    localparam MAX_ROWS       = 8;
    localparam MAX_BURST      = 8;
    localparam DIM_BITS       = 16;
    localparam TAG_BITS       = $clog2(CMD_SLOTS);

    localparam REG_CTRL        = 8'h00;
    localparam REG_OPCODE      = 8'h04;
    localparam REG_DEPENDS     = 8'h08;
    localparam REG_SRC_BASE    = 8'h0C;
    localparam REG_DST_BASE    = 8'h10;
    localparam REG_SRC_STRIDE  = 8'h14;
    localparam REG_DST_STRIDE  = 8'h18;
    localparam REG_ROW_LEN     = 8'h1C;
    localparam REG_ROW_COUNT   = 8'h20;
    localparam REG_BURST_LEN   = 8'h24;
    localparam REG_SRC_DEPTH   = 8'h28;
    localparam REG_DST_DEPTH   = 8'h2C;
    localparam REG_MATRIX_M    = 8'h30;
    localparam REG_MATRIX_N    = 8'h34;
    localparam REG_MATRIX_K    = 8'h38;
    localparam REG_PUSH_TAG    = 8'h3C;
    localparam REG_STATUS      = 8'h40;
    localparam REG_DONE_MASK   = 8'h44;
    localparam REG_ERROR_TAG   = 8'h48;
    localparam REG_IRQ_ENABLE  = 8'h4C;
    localparam REG_IRQ_STATUS  = 8'h50;

    localparam OP_LOAD_ACTIVATIONS = 3'd1;
    localparam OP_LOAD_WEIGHTS     = 3'd2;
    localparam OP_CONFIGURE_GEMM   = 3'd3;
    localparam OP_EXECUTE_GEMM     = 3'd4;
    localparam OP_STORE_OUTPUT     = 3'd5;

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n;

    reg  [AXI_ADDR_WIDTH-1:0] s_axi_awaddr;
    reg  s_axi_awvalid;
    wire s_axi_awready;
    reg  [31:0] s_axi_wdata;
    reg  [3:0] s_axi_wstrb;
    reg  s_axi_wvalid;
    wire s_axi_wready;
    wire [1:0] s_axi_bresp;
    wire s_axi_bvalid;
    reg  s_axi_bready;
    reg  [AXI_ADDR_WIDTH-1:0] s_axi_araddr;
    reg  s_axi_arvalid;
    wire s_axi_arready;
    wire [31:0] s_axi_rdata;
    wire [1:0] s_axi_rresp;
    wire s_axi_rvalid;
    reg  s_axi_rready;

    wire push_valid, push_ready;
    wire [2:0] push_opcode;
    wire [CMD_SLOTS-1:0] push_depends_mask;
    wire [$clog2(MAX_ROW_LEN+1)-1:0] push_row_len;
    wire [$clog2(MAX_ROWS+1)-1:0] push_row_count;
    wire [ADDR_WIDTH-1:0] push_src_base, push_dst_base, push_src_stride, push_dst_stride;
    wire [$clog2(MAX_BURST+1)-1:0] push_burst_len;
    wire [ADDR_WIDTH-1:0] push_src_depth, push_dst_depth;
    wire [DIM_BITS-1:0] push_matrix_m, push_matrix_n, push_matrix_k;
    wire [TAG_BITS-1:0] push_tag;

    wire idle;
    wire [CMD_SLOTS-1:0] done_mask;
    wire error;
    wire [TAG_BITS-1:0] error_tag;
    wire irq;

    axi4lite_slave_regs #(
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .CMD_SLOTS(CMD_SLOTS), .ADDR_WIDTH(ADDR_WIDTH),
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

    wire [CMD_SLOTS-1:0] busy_unused, done_unused, error_unused;
    wire [CMD_SLOTS*3-1:0] error_code_unused;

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

    // channel 0, load activations, external host memory through a read bridge into a real activation_sram
    wire dma0_src_en; wire [ADDR_WIDTH-1:0] dma0_src_addr;
    wire [7:0] dma0_src_rd_data; wire dma0_src_rd_valid;
    wire act_wr_en; wire [ADDR_WIDTH-1:0] act_wr_addr; wire [7:0] act_wr_data;
    wire act_rd_valid; wire [7:0] act_rd_data; wire act_error;
    reg act_rd_en; reg [ADDR_WIDTH-1:0] act_rd_addr;

    dma_channel #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST)) u_dma0 (
        .clk(clk), .rst_n(rst_n),
        .start(dma0_start), .row_len(dma0_row_len), .row_count(dma0_row_count),
        .src_base(dma0_src_base), .dst_base(dma0_dst_base),
        .src_stride(dma0_src_stride), .dst_stride(dma0_dst_stride),
        .burst_len(dma0_burst_len), .src_depth(dma0_src_depth), .dst_depth(dma0_dst_depth),
        .busy(dma0_busy), .done(dma0_done), .error(dma0_error), .error_code(),
        .bus_req(), .bus_gnt(1'b1),
        .src_en(dma0_src_en), .src_addr(dma0_src_addr), .src_rd_data(dma0_src_rd_data), .src_rd_valid(dma0_src_rd_valid),
        .dst_en(act_wr_en), .dst_we(), .dst_addr(act_wr_addr), .dst_wr_data(act_wr_data)
    );

    wire [31:0] dma0_axi_araddr; wire dma0_axi_arvalid, dma0_axi_arready;
    wire [31:0] dma0_axi_rdata; wire [1:0] dma0_axi_rresp; wire dma0_axi_rvalid, dma0_axi_rready;

    axi4_read_bridge #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .AXI_ADDR_WIDTH(32), .AXI_DATA_WIDTH(32)) u_rbridge0 (
        .clk(clk), .rst_n(rst_n),
        .mem_en(dma0_src_en), .mem_addr(dma0_src_addr), .mem_rd_data(dma0_src_rd_data), .mem_rd_valid(dma0_src_rd_valid),
        .m_axi_araddr(dma0_axi_araddr), .m_axi_arvalid(dma0_axi_arvalid), .m_axi_arready(dma0_axi_arready),
        .m_axi_arlen(), .m_axi_arsize(), .m_axi_arburst(),
        .m_axi_rdata(dma0_axi_rdata), .m_axi_rresp(dma0_axi_rresp), .m_axi_rlast(1'b1), .m_axi_rvalid(dma0_axi_rvalid), .m_axi_rready(dma0_axi_rready)
    );

    axi4_slave_mem #(.AXI_ADDR_WIDTH(32), .AXI_DATA_WIDTH(32), .DEPTH(256), .READ_LATENCY(2), .WRITE_LATENCY(0)) u_ext_act (
        .clk(clk), .rst_n(rst_n),
        .s_axi_araddr(dma0_axi_araddr), .s_axi_arvalid(dma0_axi_arvalid), .s_axi_arready(dma0_axi_arready),
        .s_axi_rdata(dma0_axi_rdata), .s_axi_rresp(dma0_axi_rresp), .s_axi_rvalid(dma0_axi_rvalid), .s_axi_rready(dma0_axi_rready),
        .s_axi_awaddr(32'd0), .s_axi_awvalid(1'b0), .s_axi_awready(),
        .s_axi_wdata(32'd0), .s_axi_wstrb(4'd0), .s_axi_wvalid(1'b0), .s_axi_wready(),
        .s_axi_bresp(), .s_axi_bvalid(), .s_axi_bready(1'b0)
    );

    activation_sram #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .DEPTH(256)) u_act_sram (
        .clk(clk), .rst_n(rst_n),
        .wr_en(act_wr_en), .wr_addr(act_wr_addr), .wr_data(act_wr_data),
        .rd_en(act_rd_en), .rd_addr(act_rd_addr), .rd_data(act_rd_data), .rd_valid(act_rd_valid),
        .error(act_error)
    );

    // channel 1, load weights, same shape as channel 0
    wire dma1_src_en; wire [ADDR_WIDTH-1:0] dma1_src_addr;
    wire [7:0] dma1_src_rd_data; wire dma1_src_rd_valid;
    wire wgt_wr_en; wire [ADDR_WIDTH-1:0] wgt_wr_addr; wire [7:0] wgt_wr_data;
    wire wgt_rd_valid; wire [7:0] wgt_rd_data; wire wgt_error;
    reg wgt_rd_en; reg [ADDR_WIDTH-1:0] wgt_rd_addr;

    dma_channel #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST)) u_dma1 (
        .clk(clk), .rst_n(rst_n),
        .start(dma1_start), .row_len(dma1_row_len), .row_count(dma1_row_count),
        .src_base(dma1_src_base), .dst_base(dma1_dst_base),
        .src_stride(dma1_src_stride), .dst_stride(dma1_dst_stride),
        .burst_len(dma1_burst_len), .src_depth(dma1_src_depth), .dst_depth(dma1_dst_depth),
        .busy(dma1_busy), .done(dma1_done), .error(dma1_error), .error_code(),
        .bus_req(), .bus_gnt(1'b1),
        .src_en(dma1_src_en), .src_addr(dma1_src_addr), .src_rd_data(dma1_src_rd_data), .src_rd_valid(dma1_src_rd_valid),
        .dst_en(wgt_wr_en), .dst_we(), .dst_addr(wgt_wr_addr), .dst_wr_data(wgt_wr_data)
    );

    wire [31:0] dma1_axi_araddr; wire dma1_axi_arvalid, dma1_axi_arready;
    wire [31:0] dma1_axi_rdata; wire [1:0] dma1_axi_rresp; wire dma1_axi_rvalid, dma1_axi_rready;

    axi4_read_bridge #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .AXI_ADDR_WIDTH(32), .AXI_DATA_WIDTH(32)) u_rbridge1 (
        .clk(clk), .rst_n(rst_n),
        .mem_en(dma1_src_en), .mem_addr(dma1_src_addr), .mem_rd_data(dma1_src_rd_data), .mem_rd_valid(dma1_src_rd_valid),
        .m_axi_araddr(dma1_axi_araddr), .m_axi_arvalid(dma1_axi_arvalid), .m_axi_arready(dma1_axi_arready),
        .m_axi_arlen(), .m_axi_arsize(), .m_axi_arburst(),
        .m_axi_rdata(dma1_axi_rdata), .m_axi_rresp(dma1_axi_rresp), .m_axi_rlast(1'b1), .m_axi_rvalid(dma1_axi_rvalid), .m_axi_rready(dma1_axi_rready)
    );

    axi4_slave_mem #(.AXI_ADDR_WIDTH(32), .AXI_DATA_WIDTH(32), .DEPTH(256), .READ_LATENCY(3), .WRITE_LATENCY(0)) u_ext_wgt (
        .clk(clk), .rst_n(rst_n),
        .s_axi_araddr(dma1_axi_araddr), .s_axi_arvalid(dma1_axi_arvalid), .s_axi_arready(dma1_axi_arready),
        .s_axi_rdata(dma1_axi_rdata), .s_axi_rresp(dma1_axi_rresp), .s_axi_rvalid(dma1_axi_rvalid), .s_axi_rready(dma1_axi_rready),
        .s_axi_awaddr(32'd0), .s_axi_awvalid(1'b0), .s_axi_awready(),
        .s_axi_wdata(32'd0), .s_axi_wstrb(4'd0), .s_axi_wvalid(1'b0), .s_axi_wready(),
        .s_axi_bresp(), .s_axi_bvalid(), .s_axi_bready(1'b0)
    );

    weight_sram #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .DEPTH(256)) u_wgt_sram (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wgt_wr_en), .wr_addr(wgt_wr_addr), .wr_data(wgt_wr_data),
        .rd_en(wgt_rd_en), .rd_addr(wgt_rd_addr), .rd_data(wgt_rd_data), .rd_valid(wgt_rd_valid),
        .error(wgt_error)
    );

    // channel 2, store output, a real output_sram pre loaded with a known pattern standing in for a finished gemm result, out through a write bridge to external host memory
    wire out_rd_en_dma; wire [ADDR_WIDTH-1:0] out_rd_addr_dma;
    wire [31:0] out_rd_data_dma; wire out_rd_valid_dma;
    reg out_wr_en; reg [ADDR_WIDTH-1:0] out_wr_addr; reg signed [31:0] out_wr_data;
    wire out_error;
    wire dma2_dst_en, dma2_dst_we; wire [ADDR_WIDTH-1:0] dma2_dst_addr; wire [31:0] dma2_dst_wr_data;
    wire dma2_overflow;

    dma_channel #(.DATA_WIDTH(32), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST)) u_dma2 (
        .clk(clk), .rst_n(rst_n),
        .start(dma2_start), .row_len(dma2_row_len), .row_count(dma2_row_count),
        .src_base(dma2_src_base), .dst_base(dma2_dst_base),
        .src_stride(dma2_src_stride), .dst_stride(dma2_dst_stride),
        .burst_len(dma2_burst_len), .src_depth(dma2_src_depth), .dst_depth(dma2_dst_depth),
        .busy(dma2_busy), .done(dma2_done), .error(dma2_error), .error_code(),
        .bus_req(), .bus_gnt(1'b1),
        .src_en(out_rd_en_dma), .src_addr(out_rd_addr_dma), .src_rd_data(out_rd_data_dma), .src_rd_valid(out_rd_valid_dma),
        .dst_en(dma2_dst_en), .dst_we(dma2_dst_we), .dst_addr(dma2_dst_addr), .dst_wr_data(dma2_dst_wr_data)
    );

    output_sram #(.DATA_WIDTH(32), .ADDR_WIDTH(ADDR_WIDTH), .DEPTH(256)) u_out_sram (
        .clk(clk), .rst_n(rst_n),
        .wr_en(out_wr_en), .wr_addr(out_wr_addr), .wr_data(out_wr_data),
        .rd_en(out_rd_en_dma), .rd_addr(out_rd_addr_dma), .rd_data(out_rd_data_dma), .rd_valid(out_rd_valid_dma),
        .error(out_error)
    );

    wire [31:0] dma2_axi_awaddr; wire dma2_axi_awvalid, dma2_axi_awready;
    wire [31:0] dma2_axi_wdata; wire [3:0] dma2_axi_wstrb; wire dma2_axi_wvalid, dma2_axi_wready;
    wire [1:0] dma2_axi_bresp; wire dma2_axi_bvalid, dma2_axi_bready;

    axi4_write_bridge #(.DATA_WIDTH(32), .ADDR_WIDTH(ADDR_WIDTH), .AXI_ADDR_WIDTH(32), .AXI_DATA_WIDTH(32), .FIFO_DEPTH(4)) u_wbridge2 (
        .clk(clk), .rst_n(rst_n),
        .mem_en(dma2_dst_en), .mem_we(dma2_dst_we), .mem_addr(dma2_dst_addr), .mem_wr_data(dma2_dst_wr_data), .overflow(dma2_overflow),
        .m_axi_awaddr(dma2_axi_awaddr), .m_axi_awvalid(dma2_axi_awvalid), .m_axi_awready(dma2_axi_awready),
        .m_axi_awlen(), .m_axi_awsize(), .m_axi_awburst(),
        .m_axi_wdata(dma2_axi_wdata), .m_axi_wstrb(dma2_axi_wstrb), .m_axi_wlast(), .m_axi_wvalid(dma2_axi_wvalid), .m_axi_wready(dma2_axi_wready),
        .m_axi_bresp(dma2_axi_bresp), .m_axi_bvalid(dma2_axi_bvalid), .m_axi_bready(dma2_axi_bready)
    );

    axi4_slave_mem #(.AXI_ADDR_WIDTH(32), .AXI_DATA_WIDTH(32), .DEPTH(256), .READ_LATENCY(0), .WRITE_LATENCY(2)) u_ext_store (
        .clk(clk), .rst_n(rst_n),
        .s_axi_araddr(32'd0), .s_axi_arvalid(1'b0), .s_axi_arready(),
        .s_axi_rdata(), .s_axi_rresp(), .s_axi_rvalid(), .s_axi_rready(1'b0),
        .s_axi_awaddr(dma2_axi_awaddr), .s_axi_awvalid(dma2_axi_awvalid), .s_axi_awready(dma2_axi_awready),
        .s_axi_wdata(dma2_axi_wdata), .s_axi_wstrb(dma2_axi_wstrb), .s_axi_wvalid(dma2_axi_wvalid), .s_axi_wready(dma2_axi_wready),
        .s_axi_bresp(dma2_axi_bresp), .s_axi_bvalid(dma2_axi_bvalid), .s_axi_bready(dma2_axi_bready)
    );

    reg gemm_a_wr_en, gemm_b_wr_en;
    reg [3:0] gemm_a_wr_row, gemm_b_wr_col;
    reg [4:0] gemm_a_wr_k, gemm_b_wr_k;
    reg signed [7:0] gemm_a_wr_data, gemm_b_wr_data;
    reg [3:0] gemm_c_rd_row, gemm_c_rd_col;
    reg gemm_c_rd_en;
    wire signed [31:0] gemm_c_rd_data;
    wire gemm_c_rd_valid;
    reg gemm_ext_act_en, gemm_ext_act_we, gemm_ext_wgt_en, gemm_ext_wgt_we;
    reg [8:0] gemm_ext_act_addr, gemm_ext_wgt_addr;
    reg signed [7:0] gemm_ext_act_wr_data, gemm_ext_wgt_wr_data;

    gemm_controller dut_gemm (
        .clk(clk), .rst_n(rst_n), .start(gemm_start),
        .matrix_m(gemm_matrix_m), .matrix_n(gemm_matrix_n), .matrix_k(gemm_matrix_k),
        .a_wr_en(gemm_a_wr_en), .a_wr_row(gemm_a_wr_row), .a_wr_k(gemm_a_wr_k), .a_wr_data(gemm_a_wr_data),
        .b_wr_en(gemm_b_wr_en), .b_wr_k(gemm_b_wr_k), .b_wr_col(gemm_b_wr_col), .b_wr_data(gemm_b_wr_data),
        .busy(gemm_busy), .done(gemm_done), .error(gemm_error), .error_code(),
        .c_rd_row(gemm_c_rd_row), .c_rd_col(gemm_c_rd_col), .c_rd_en(gemm_c_rd_en),
        .c_rd_data(gemm_c_rd_data), .c_rd_valid(gemm_c_rd_valid),
        .ext_act_req_en(gemm_ext_act_en), .ext_act_req_we(gemm_ext_act_we), .ext_act_req_addr(gemm_ext_act_addr),
        .ext_act_req_wr_data(gemm_ext_act_wr_data), .ext_act_rd_data(), .ext_act_rd_valid(), .ext_act_stall(),
        .ext_wgt_req_en(gemm_ext_wgt_en), .ext_wgt_req_we(gemm_ext_wgt_we), .ext_wgt_req_addr(gemm_ext_wgt_addr),
        .ext_wgt_req_wr_data(gemm_ext_wgt_wr_data), .ext_wgt_rd_data(), .ext_wgt_rd_valid(), .ext_wgt_stall()
    );

    task axi_write(input [AXI_ADDR_WIDTH-1:0] addr, input [31:0] data);
        begin
            s_axi_awaddr = addr; s_axi_awvalid = 1'b1;
            s_axi_wdata = data; s_axi_wstrb = 4'hF; s_axi_wvalid = 1'b1;
            s_axi_bready = 1'b1;
            @(negedge clk);
            while (!s_axi_bvalid) @(negedge clk);
            s_axi_awvalid = 1'b0; s_axi_wvalid = 1'b0;
            @(negedge clk);
            s_axi_bready = 1'b0;
        end
    endtask

    task axi_read(input [AXI_ADDR_WIDTH-1:0] addr, output [31:0] data);
        begin
            s_axi_araddr = addr; s_axi_arvalid = 1'b1;
            s_axi_rready = 1'b1;
            @(negedge clk);
            while (!s_axi_rvalid) @(negedge clk);
            data = s_axi_rdata;
            s_axi_arvalid = 1'b0;
            @(negedge clk);
            s_axi_rready = 1'b0;
        end
    endtask

    reg [31:0] push_tag_captured;

    task push_command(
        input [2:0] opcode, input [CMD_SLOTS-1:0] depends,
        input [ADDR_WIDTH-1:0] src_base, input [ADDR_WIDTH-1:0] dst_base, input [$clog2(MAX_ROW_LEN+1)-1:0] row_len,
        input [DIM_BITS-1:0] mm, input [DIM_BITS-1:0] mn, input [DIM_BITS-1:0] mk,
        output [31:0] tag
    );
        begin
            axi_write(REG_OPCODE, {29'd0, opcode});
            axi_write(REG_DEPENDS, {{(32-CMD_SLOTS){1'b0}}, depends});
            axi_write(REG_SRC_BASE, {{(32-ADDR_WIDTH){1'b0}}, src_base});
            axi_write(REG_DST_BASE, {{(32-ADDR_WIDTH){1'b0}}, dst_base});
            axi_write(REG_SRC_STRIDE, 32'd0);
            axi_write(REG_DST_STRIDE, 32'd0);
            axi_write(REG_ROW_LEN, {{(32-$clog2(MAX_ROW_LEN+1)){1'b0}}, row_len});
            axi_write(REG_ROW_COUNT, 32'd1);
            axi_write(REG_BURST_LEN, 32'd4);
            axi_write(REG_SRC_DEPTH, 32'd200);
            axi_write(REG_DST_DEPTH, 32'd200);
            axi_write(REG_MATRIX_M, {{(32-DIM_BITS){1'b0}}, mm});
            axi_write(REG_MATRIX_N, {{(32-DIM_BITS){1'b0}}, mn});
            axi_write(REG_MATRIX_K, {{(32-DIM_BITS){1'b0}}, mk});
            axi_write(REG_CTRL, 32'd1);
            axi_read(REG_PUSH_TAG, tag);
        end
    endtask

    task wait_done_mask_bit(input [31:0] tag);
        reg [31:0] rb;
        begin
            rb = 32'd0;
            while ((rb & (32'd1 << tag)) == 32'd0) begin
                axi_read(REG_DONE_MASK, rb);
            end
            axi_write(REG_DONE_MASK, (32'd1 << tag));
        end
    endtask

    task load_a(input [3:0] row, input [4:0] k, input signed [7:0] d);
        begin gemm_a_wr_en=1; gemm_a_wr_row=row; gemm_a_wr_k=k; gemm_a_wr_data=d; @(negedge clk); gemm_a_wr_en=0; end
    endtask
    task load_b(input [4:0] k, input [3:0] col, input signed [7:0] d);
        begin gemm_b_wr_en=1; gemm_b_wr_k=k; gemm_b_wr_col=col; gemm_b_wr_data=d; @(negedge clk); gemm_b_wr_en=0; end
    endtask

    integer errors, i;
    reg [31:0] readback, t_act, t_wgt, t_cfg, t_exec, t_store;

    task check_bit(input [511:0] label, input got, input expected);
        begin
            if (got !== expected) begin
                $display("FAIL: %0s = %b, expected %b", label, got, expected);
                errors = errors + 1;
            end else begin
                $display("PASS: %0s = %b", label, got);
            end
        end
    endtask

    task check_int(input [511:0] label, input [31:0] got, input [31:0] expected);
        begin
            if (got !== expected) begin
                $display("FAIL: %0s = %0d, expected %0d", label, got, expected);
                errors = errors + 1;
            end else begin
                $display("PASS: %0s = %0d", label, got);
            end
        end
    endtask

    initial begin
        errors = 0;
        rst_n = 0;
        s_axi_awaddr=0; s_axi_awvalid=0; s_axi_wdata=0; s_axi_wstrb=0; s_axi_wvalid=0; s_axi_bready=0;
        s_axi_araddr=0; s_axi_arvalid=0; s_axi_rready=0;
        act_rd_en=0; act_rd_addr=0; wgt_rd_en=0; wgt_rd_addr=0;
        out_wr_en=0; out_wr_addr=0; out_wr_data=0;
        gemm_a_wr_en=0; gemm_b_wr_en=0; gemm_c_rd_en=0; gemm_c_rd_row=0; gemm_c_rd_col=0;
        gemm_ext_act_en=0; gemm_ext_act_we=0; gemm_ext_act_addr=0; gemm_ext_act_wr_data=0;
        gemm_ext_wgt_en=0; gemm_ext_wgt_we=0; gemm_ext_wgt_addr=0; gemm_ext_wgt_wr_data=0;
        for (i = 0; i < 256; i = i + 1) begin
            u_ext_act.mem[i] = i + 1;
            u_ext_wgt.mem[i] = i + 101;
        end
        @(negedge clk); rst_n = 1; @(negedge clk);

        out_wr_en = 1'b1;
        for (i = 0; i < 4; i = i + 1) begin
            out_wr_addr = i[ADDR_WIDTH-1:0];
            out_wr_data = 32'sd900 + i;
            @(negedge clk);
        end
        out_wr_en = 1'b0;

        load_a(0, 0, 8'sd2); load_a(0, 1, 8'sd3);
        load_a(1, 0, 8'sd4); load_a(1, 1, 8'sd5);
        load_b(0, 0, 8'sd6); load_b(0, 1, 8'sd7);
        load_b(1, 0, 8'sd8); load_b(1, 1, 8'sd9);

        axi_write(REG_IRQ_ENABLE, 32'd1);

        push_command(OP_LOAD_ACTIVATIONS, {CMD_SLOTS{1'b0}}, 8'd0, 8'd0, 32, 0, 0, 0, t_act);
        push_command(OP_LOAD_WEIGHTS, {CMD_SLOTS{1'b0}}, 8'd0, 8'd0, 32, 0, 0, 0, t_wgt);
        push_command(OP_CONFIGURE_GEMM, {CMD_SLOTS{1'b0}}, 0, 0, 0, 16'd2, 16'd2, 16'd2, t_cfg);
        axi_write(REG_DONE_MASK, (32'd1 << t_cfg));
        push_command(OP_EXECUTE_GEMM, ((32'd1 << t_act) | (32'd1 << t_wgt)), 0, 0, 0, 0, 0, 0, t_exec);
        @(negedge clk);
        check_bit("the two loads dispatched concurrently to their own dma channels", (dma0_busy && dma1_busy), 1'b1);

        wait_done_mask_bit(t_exec);
        axi_write(REG_DONE_MASK, 32'hF);
        axi_read(REG_STATUS, readback);
        check_int("no error anywhere in the pipeline after execute completes", readback[1], 32'd0);
        check_bit("irq line asserted once execute completed", irq, 1'b1);
        axi_write(REG_IRQ_STATUS, 32'h3);
        check_bit("irq line deasserts once its status is cleared", irq, 1'b0);

        act_rd_en = 1'b1; act_rd_addr = 8'd0; @(negedge clk); act_rd_en = 1'b0;
        check_int("activation sram loaded correctly through the read bridge", act_rd_data, 32'd1);
        act_rd_en = 1'b1; act_rd_addr = 8'd3; @(negedge clk); act_rd_en = 1'b0;
        check_int("activation sram loaded correctly at the last element", act_rd_data, 32'd4);

        wgt_rd_en = 1'b1; wgt_rd_addr = 8'd0; @(negedge clk); wgt_rd_en = 1'b0;
        check_int("weight sram loaded correctly through the read bridge", wgt_rd_data, 32'd101);

        gemm_c_rd_row = 0; gemm_c_rd_col = 0; gemm_c_rd_en = 1'b1; @(negedge clk); gemm_c_rd_en = 1'b0;
        check_int("gemm controller computed the correct result C[0][0]", gemm_c_rd_data, 32'sd36);
        gemm_c_rd_row = 1; gemm_c_rd_col = 1; gemm_c_rd_en = 1'b1; @(negedge clk); gemm_c_rd_en = 1'b0;
        check_int("gemm controller computed the correct result C[1][1]", gemm_c_rd_data, 32'sd73);

        push_command(OP_STORE_OUTPUT, (32'd1 << t_exec), 8'd0, 8'd100, 4, 0, 0, 0, t_store);
        wait_done_mask_bit(t_store);

        while (!(u_wbridge2.state == 2'd0 && !u_wbridge2.fifo_rd_valid)) @(negedge clk);

        check_int("store output wrote the pre loaded output sram pattern out", u_ext_store.mem[100], 32'sd900);
        check_int("store output wrote the last element correctly", u_ext_store.mem[103], 32'sd903);

        axi_read(REG_STATUS, readback);
        check_int("whole pipeline reports idle at the end", readback[0], 32'd1);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
