`timescale 1ns/1ps

// unit level checks for axi4_interconnect.v, reusing two already verified axi4_read_bridge instances and one axi4_write_bridge instance as the masters so this test isolates the interconnect's own arbitration and response routing rather than re-testing the bridges, all three share one real axi4_slave_mem instance behind the interconnect
module axi4_interconnect_tb;

    localparam DATA_WIDTH     = 8;
    localparam ADDR_WIDTH     = 8;
    localparam AXI_ADDR_WIDTH = 32;
    localparam AXI_DATA_WIDTH = 32;

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n;

    reg  mem_en0;
    reg  [ADDR_WIDTH-1:0] mem_addr0;
    wire [DATA_WIDTH-1:0] mem_rd_data0;
    wire mem_rd_valid0;

    wire [AXI_ADDR_WIDTH-1:0] araddr0; wire arvalid0, arready0;
    wire [AXI_DATA_WIDTH-1:0] rdata0; wire [1:0] rresp0; wire rvalid0, rready0;

    axi4_read_bridge #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH)) u_rbridge0 (
        .clk(clk), .rst_n(rst_n),
        .mem_en(mem_en0), .mem_addr(mem_addr0), .mem_rd_data(mem_rd_data0), .mem_rd_valid(mem_rd_valid0),
        .m_axi_araddr(araddr0), .m_axi_arvalid(arvalid0), .m_axi_arready(arready0),
        .m_axi_arlen(), .m_axi_arsize(), .m_axi_arburst(),
        .m_axi_rdata(rdata0), .m_axi_rresp(rresp0), .m_axi_rlast(1'b1), .m_axi_rvalid(rvalid0), .m_axi_rready(rready0)
    );

    reg  mem_en1;
    reg  [ADDR_WIDTH-1:0] mem_addr1;
    wire [DATA_WIDTH-1:0] mem_rd_data1;
    wire mem_rd_valid1;

    wire [AXI_ADDR_WIDTH-1:0] araddr1; wire arvalid1, arready1;
    wire [AXI_DATA_WIDTH-1:0] rdata1; wire [1:0] rresp1; wire rvalid1, rready1;

    axi4_read_bridge #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH)) u_rbridge1 (
        .clk(clk), .rst_n(rst_n),
        .mem_en(mem_en1), .mem_addr(mem_addr1), .mem_rd_data(mem_rd_data1), .mem_rd_valid(mem_rd_valid1),
        .m_axi_araddr(araddr1), .m_axi_arvalid(arvalid1), .m_axi_arready(arready1),
        .m_axi_arlen(), .m_axi_arsize(), .m_axi_arburst(),
        .m_axi_rdata(rdata1), .m_axi_rresp(rresp1), .m_axi_rlast(1'b1), .m_axi_rvalid(rvalid1), .m_axi_rready(rready1)
    );

    reg  mem_en_w, mem_we_w;
    reg  [ADDR_WIDTH-1:0] mem_addr_w;
    reg  [DATA_WIDTH-1:0] mem_wr_data_w;
    wire overflow_w;

    wire [AXI_ADDR_WIDTH-1:0] awaddr_w; wire awvalid_w, awready_w;
    wire [AXI_DATA_WIDTH-1:0] wdata_w; wire [3:0] wstrb_w; wire wvalid_w, wready_w;
    wire [1:0] bresp_w; wire bvalid_w, bready_w;

    axi4_write_bridge #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH), .FIFO_DEPTH(4)) u_wbridge (
        .clk(clk), .rst_n(rst_n),
        .mem_en(mem_en_w), .mem_we(mem_we_w), .mem_addr(mem_addr_w), .mem_wr_data(mem_wr_data_w), .overflow(overflow_w),
        .m_axi_awaddr(awaddr_w), .m_axi_awvalid(awvalid_w), .m_axi_awready(awready_w),
        .m_axi_awlen(), .m_axi_awsize(), .m_axi_awburst(),
        .m_axi_wdata(wdata_w), .m_axi_wstrb(wstrb_w), .m_axi_wlast(), .m_axi_wvalid(wvalid_w), .m_axi_wready(wready_w),
        .m_axi_bresp(bresp_w), .m_axi_bvalid(bvalid_w), .m_axi_bready(bready_w)
    );

    wire [AXI_ADDR_WIDTH-1:0] m_araddr; wire m_arvalid; wire m_arready;
    wire [AXI_DATA_WIDTH-1:0] m_rdata; wire [1:0] m_rresp; wire m_rvalid; wire m_rready;
    wire [AXI_ADDR_WIDTH-1:0] m_awaddr; wire m_awvalid; wire m_awready;
    wire [AXI_DATA_WIDTH-1:0] m_wdata; wire [3:0] m_wstrb; wire m_wvalid; wire m_wready;
    wire [1:0] m_bresp; wire m_bvalid; wire m_bready;

    axi4_interconnect #(
        .NUM_READ_MASTERS(2), .NUM_WRITE_MASTERS(1),
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .s_axi_araddr_flat({araddr1, araddr0}),
        .s_axi_arvalid_flat({arvalid1, arvalid0}),
        .s_axi_arready_flat({arready1, arready0}),
        .s_axi_rdata_flat({rdata1, rdata0}),
        .s_axi_rresp_flat({rresp1, rresp0}),
        .s_axi_rvalid_flat({rvalid1, rvalid0}),
        .s_axi_rready_flat({rready1, rready0}),
        .s_axi_awaddr_flat(awaddr_w),
        .s_axi_awvalid_flat(awvalid_w),
        .s_axi_awready_flat(awready_w),
        .s_axi_wdata_flat(wdata_w),
        .s_axi_wstrb_flat(wstrb_w),
        .s_axi_wvalid_flat(wvalid_w),
        .s_axi_wready_flat(wready_w),
        .s_axi_bresp_flat(bresp_w),
        .s_axi_bvalid_flat(bvalid_w),
        .s_axi_bready_flat(bready_w),
        .m_axi_araddr(m_araddr), .m_axi_arvalid(m_arvalid), .m_axi_arready(m_arready),
        .m_axi_rdata(m_rdata), .m_axi_rresp(m_rresp), .m_axi_rvalid(m_rvalid), .m_axi_rready(m_rready),
        .m_axi_awaddr(m_awaddr), .m_axi_awvalid(m_awvalid), .m_axi_awready(m_awready),
        .m_axi_wdata(m_wdata), .m_axi_wstrb(m_wstrb), .m_axi_wvalid(m_wvalid), .m_axi_wready(m_wready),
        .m_axi_bresp(m_bresp), .m_axi_bvalid(m_bvalid), .m_axi_bready(m_bready)
    );

    axi4_slave_mem #(.AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH), .DEPTH(256), .READ_LATENCY(3), .WRITE_LATENCY(2)) u_mem (
        .clk(clk), .rst_n(rst_n),
        .s_axi_araddr(m_araddr), .s_axi_arvalid(m_arvalid), .s_axi_arready(m_arready),
        .s_axi_rdata(m_rdata), .s_axi_rresp(m_rresp), .s_axi_rvalid(m_rvalid), .s_axi_rready(m_rready),
        .s_axi_awaddr(m_awaddr), .s_axi_awvalid(m_awvalid), .s_axi_awready(m_awready),
        .s_axi_wdata(m_wdata), .s_axi_wstrb(m_wstrb), .s_axi_wvalid(m_wvalid), .s_axi_wready(m_wready),
        .s_axi_bresp(m_bresp), .s_axi_bvalid(m_bvalid), .s_axi_bready(m_bready)
    );

    integer errors;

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

    integer i;

    initial begin
        errors = 0;
        rst_n = 0;
        mem_en0 = 0; mem_addr0 = 0;
        mem_en1 = 0; mem_addr1 = 0;
        mem_en_w = 0; mem_we_w = 0; mem_addr_w = 0; mem_wr_data_w = 0;
        for (i = 0; i < 256; i = i + 1) u_mem.mem[i] = i + 1;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        mem_en0 = 1'b1; mem_addr0 = 8'd10;
        @(negedge clk);
        mem_en0 = 1'b0;
        while (!mem_rd_valid0) @(negedge clk);
        check_int("read master 0 reads its own address correctly", mem_rd_data0, 32'd11);

        mem_en1 = 1'b1; mem_addr1 = 8'd20;
        @(negedge clk);
        mem_en1 = 1'b0;
        while (!mem_rd_valid1) @(negedge clk);
        check_int("read master 1 reads its own address correctly", mem_rd_data1, 32'd21);

        mem_en0 = 1'b1; mem_addr0 = 8'd30;
        mem_en1 = 1'b1; mem_addr1 = 8'd40;
        @(negedge clk);
        mem_en0 = 1'b0;
        mem_en1 = 1'b0;
        while (!mem_rd_valid0) @(negedge clk);
        check_int("read master 0 still gets its own data under contention", mem_rd_data0, 32'd31);
        while (!mem_rd_valid1) @(negedge clk);
        check_int("read master 1 still gets its own data under contention", mem_rd_data1, 32'd41);

        mem_en_w = 1'b1; mem_we_w = 1'b1; mem_addr_w = 8'd50; mem_wr_data_w = 8'd77;
        @(negedge clk);
        mem_en_w = 1'b0; mem_we_w = 1'b0;
        while (u_mem.mem[50] !== 32'd77) @(negedge clk);
        check_int("the write master's data lands at the right address", u_mem.mem[50], 32'd77);

        mem_en0 = 1'b1; mem_addr0 = 8'd60;
        mem_en_w = 1'b1; mem_we_w = 1'b1; mem_addr_w = 8'd51; mem_wr_data_w = 8'd88;
        @(negedge clk);
        mem_en0 = 1'b0;
        mem_en_w = 1'b0; mem_we_w = 1'b0;
        while (!mem_rd_valid0) @(negedge clk);
        check_int("a concurrent read is unaffected by an in flight write", mem_rd_data0, 32'd61);
        while (u_mem.mem[51] !== 32'd88) @(negedge clk);
        check_int("a concurrent write is unaffected by an in flight read", u_mem.mem[51], 32'd88);

        rst_n = 0;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        mem_en1 = 1'b1; mem_addr1 = 8'd70;
        @(negedge clk);
        mem_en1 = 1'b0;
        while (!mem_rd_valid1) @(negedge clk);
        check_int("a read after reset still works correctly", mem_rd_data1, 32'd71);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
