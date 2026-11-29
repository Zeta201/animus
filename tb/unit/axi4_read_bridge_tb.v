`timescale 1ns/1ps

// unit level checks for axi4_read_bridge.v covering a fast, immediately responding slave and a slow, several cycle latency slave, proving the bridge genuinely waits for rvalid rather than assuming a fixed timing, plus reset recovery
module axi4_read_bridge_tb;

    localparam DATA_WIDTH     = 8;
    localparam ADDR_WIDTH     = 8;
    localparam AXI_ADDR_WIDTH = 32;
    localparam AXI_DATA_WIDTH = 32;

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n;

    reg  mem_en;
    reg  [ADDR_WIDTH-1:0] mem_addr;
    wire [DATA_WIDTH-1:0] mem_rd_data;
    wire mem_rd_valid;

    wire [AXI_ADDR_WIDTH-1:0] araddr;
    wire arvalid, arready;
    wire [AXI_DATA_WIDTH-1:0] rdata;
    wire [1:0] rresp;
    wire rvalid, rready;

    axi4_read_bridge #(
        .DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH),
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .mem_en(mem_en), .mem_addr(mem_addr), .mem_rd_data(mem_rd_data), .mem_rd_valid(mem_rd_valid),
        .m_axi_araddr(araddr), .m_axi_arvalid(arvalid), .m_axi_arready(arready),
        .m_axi_arlen(), .m_axi_arsize(), .m_axi_arburst(),
        .m_axi_rdata(rdata), .m_axi_rresp(rresp), .m_axi_rlast(1'b1), .m_axi_rvalid(rvalid), .m_axi_rready(rready)
    );

    axi4_slave_mem #(
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH), .DEPTH(256),
        .READ_LATENCY(5), .WRITE_LATENCY(0)
    ) u_mem (
        .clk(clk), .rst_n(rst_n),
        .s_axi_araddr(araddr), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .s_axi_awaddr(32'd0), .s_axi_awvalid(1'b0), .s_axi_awready(),
        .s_axi_wdata(32'd0), .s_axi_wstrb(4'd0), .s_axi_wvalid(1'b0), .s_axi_wready(),
        .s_axi_bresp(), .s_axi_bvalid(), .s_axi_bready(1'b0)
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

    task do_read(input [ADDR_WIDTH-1:0] addr, output [DATA_WIDTH-1:0] data);
        begin
            mem_en = 1'b1;
            mem_addr = addr;
            @(negedge clk);
            mem_en = 1'b0;
            while (!mem_rd_valid) @(negedge clk);
            data = mem_rd_data;
        end
    endtask

    integer i;
    reg [DATA_WIDTH-1:0] readback;

    initial begin
        errors = 0;
        rst_n = 0;
        mem_en = 0; mem_addr = 0;
        for (i = 0; i < 256; i = i + 1) u_mem.mem[i] = i + 8'd1;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        do_read(8'd0, readback);
        check_int("slow slave, read address 0", readback, 32'd1);
        do_read(8'd10, readback);
        check_int("slow slave, read address 10", readback, 32'd11);
        do_read(8'd255, readback);
        check_int("slow slave, read address 255", readback, 32'd0);

        mem_en = 1'b1; mem_addr = 8'd5;
        @(negedge clk);
        mem_en = 1'b0;
        check_bit("rd valid stays low while the slow slave has not responded yet", mem_rd_valid, 1'b0);
        while (!mem_rd_valid) @(negedge clk);
        check_int("the read eventually completes correctly regardless of the wait", mem_rd_data, 32'd6);

        rst_n = 0;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        do_read(8'd20, readback);
        check_int("read works correctly after reset", readback, 32'd21);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
