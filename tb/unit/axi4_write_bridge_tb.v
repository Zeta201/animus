`timescale 1ns/1ps

// unit level checks for axi4_write_bridge.v covering writes absorbed by the request fifo while a slow slave is still responding to an earlier one, backpressure once the fifo genuinely fills, overflow detection, and reset recovery
module axi4_write_bridge_tb;

    localparam DATA_WIDTH     = 8;
    localparam ADDR_WIDTH     = 8;
    localparam AXI_ADDR_WIDTH = 32;
    localparam AXI_DATA_WIDTH = 32;
    localparam FIFO_DEPTH     = 4;

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n;

    reg  mem_en, mem_we;
    reg  [ADDR_WIDTH-1:0] mem_addr;
    reg  [DATA_WIDTH-1:0] mem_wr_data;
    wire overflow;

    wire [AXI_ADDR_WIDTH-1:0] awaddr;
    wire awvalid, awready;
    wire [AXI_DATA_WIDTH-1:0] wdata;
    wire [(AXI_DATA_WIDTH/8)-1:0] wstrb;
    wire wvalid, wready;
    wire [1:0] bresp;
    wire bvalid, bready;

    axi4_write_bridge #(
        .DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH),
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH), .FIFO_DEPTH(FIFO_DEPTH)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .mem_en(mem_en), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wr_data(mem_wr_data), .overflow(overflow),
        .m_axi_awaddr(awaddr), .m_axi_awvalid(awvalid), .m_axi_awready(awready),
        .m_axi_awlen(), .m_axi_awsize(), .m_axi_awburst(),
        .m_axi_wdata(wdata), .m_axi_wstrb(wstrb), .m_axi_wlast(), .m_axi_wvalid(wvalid), .m_axi_wready(wready),
        .m_axi_bresp(bresp), .m_axi_bvalid(bvalid), .m_axi_bready(bready)
    );

    axi4_slave_mem #(
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH), .DEPTH(256),
        .READ_LATENCY(0), .WRITE_LATENCY(5), .WRITE_ACCEPT_LATENCY(10)
    ) u_mem (
        .clk(clk), .rst_n(rst_n),
        .s_axi_araddr(32'd0), .s_axi_arvalid(1'b0), .s_axi_arready(),
        .s_axi_rdata(), .s_axi_rresp(), .s_axi_rvalid(), .s_axi_rready(1'b0),
        .s_axi_awaddr(awaddr), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready)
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

    task do_write(input [ADDR_WIDTH-1:0] addr, input [DATA_WIDTH-1:0] data);
        begin
            mem_en = 1'b1; mem_we = 1'b1; mem_addr = addr; mem_wr_data = data;
            @(negedge clk);
            mem_en = 1'b0; mem_we = 1'b0;
        end
    endtask

    integer i;

    initial begin
        errors = 0;
        rst_n = 0;
        mem_en = 0; mem_we = 0; mem_addr = 0; mem_wr_data = 0;
        for (i = 0; i < 256; i = i + 1) u_mem.mem[i] = 32'd0;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        do_write(8'd10, 8'd1);
        do_write(8'd11, 8'd2);
        do_write(8'd12, 8'd3);
        check_bit("no overflow for a burst within the fifo depth", overflow, 1'b0);

        while (u_mem.mem[12] !== 32'd3) @(negedge clk);
        check_int("slow slave eventually received the first queued write", u_mem.mem[10], 32'd1);
        check_int("slow slave eventually received the second queued write", u_mem.mem[11], 32'd2);
        check_int("slow slave eventually received the last queued write", u_mem.mem[12], 32'd3);

        for (i = 0; i < FIFO_DEPTH; i = i + 1) begin
            mem_en = 1'b1; mem_we = 1'b1; mem_addr = 8'd50 + i[7:0]; mem_wr_data = 8'd50 + i[7:0];
            @(negedge clk);
        end
        mem_en = 1'b0; mem_we = 1'b0;
        #1;
        check_bit("fifo depth worth of writes queued without overflow", overflow, 1'b0);
        mem_en = 1'b1; mem_we = 1'b1; mem_addr = 8'd99; mem_wr_data = 8'd99;
        @(negedge clk);
        check_bit("one more write than the fifo can hold is reported as an overflow", overflow, 1'b1);
        mem_en = 1'b0; mem_we = 1'b0;

        while (u_mem.mem[50+FIFO_DEPTH-1] !== (50+FIFO_DEPTH-1)) @(negedge clk);
        check_int("every write that was actually queued still lands correctly", u_mem.mem[50], 32'd50);

        rst_n = 0;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        u_mem.mem[80] = 32'd0;
        do_write(8'd80, 8'd77);
        while (u_mem.mem[80] !== 32'd77) @(negedge clk);
        check_int("a write after reset still lands correctly", u_mem.mem[80], 32'd77);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
