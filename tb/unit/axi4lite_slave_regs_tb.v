`timescale 1ns/1ps

// unit level checks for axi4lite_slave_regs.v covering register write and readback, the self clearing push strobe, done mask and irq status latching with write one to clear semantics, error tag capture, and reset recovery, driven through a small AXI4 Lite master bus functional model
module axi4lite_slave_regs_tb;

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

    wire push_valid;
    reg  push_ready;
    wire [2:0] push_opcode;
    wire [CMD_SLOTS-1:0] push_depends_mask;
    wire [$clog2(MAX_ROW_LEN+1)-1:0] push_row_len;
    wire [$clog2(MAX_ROWS+1)-1:0] push_row_count;
    wire [ADDR_WIDTH-1:0] push_src_base, push_dst_base, push_src_stride, push_dst_stride;
    wire [$clog2(MAX_BURST+1)-1:0] push_burst_len;
    wire [ADDR_WIDTH-1:0] push_src_depth, push_dst_depth;
    wire [DIM_BITS-1:0] push_matrix_m, push_matrix_n, push_matrix_k;
    reg  [TAG_BITS-1:0] push_tag;

    reg idle;
    reg [CMD_SLOTS-1:0] done_mask;
    reg error;
    reg [TAG_BITS-1:0] error_tag;
    wire irq;

    axi4lite_slave_regs #(
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .CMD_SLOTS(CMD_SLOTS), .ADDR_WIDTH(ADDR_WIDTH),
        .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST), .DIM_BITS(DIM_BITS)
    ) dut (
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

    integer errors;
    reg [31:0] readback;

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
        s_axi_awaddr = 0; s_axi_awvalid = 0; s_axi_wdata = 0; s_axi_wstrb = 0; s_axi_wvalid = 0; s_axi_bready = 0;
        s_axi_araddr = 0; s_axi_arvalid = 0; s_axi_rready = 0;
        push_ready = 1'b1; push_tag = 2'd0; idle = 1'b1; done_mask = {CMD_SLOTS{1'b0}}; error = 1'b0; error_tag = {TAG_BITS{1'b0}};
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        axi_read(REG_STATUS, readback);
        check_int("after reset: status idle bit", readback[0], 32'd1);
        check_int("after reset: status error bit", readback[1], 32'd0);

        axi_write(REG_OPCODE, 32'd1);
        axi_write(REG_DEPENDS, 32'b0101);
        axi_write(REG_SRC_BASE, 32'd10);
        axi_write(REG_DST_BASE, 32'd20);
        axi_write(REG_SRC_STRIDE, 32'd3);
        axi_write(REG_DST_STRIDE, 32'd4);
        axi_write(REG_ROW_LEN, 32'd8);
        axi_write(REG_ROW_COUNT, 32'd2);
        axi_write(REG_BURST_LEN, 32'd4);
        axi_write(REG_SRC_DEPTH, 32'd100);
        axi_write(REG_DST_DEPTH, 32'd120);
        axi_write(REG_MATRIX_M, 32'd5);
        axi_write(REG_MATRIX_N, 32'd6);
        axi_write(REG_MATRIX_K, 32'd7);

        check_int("staged opcode reaches push port", push_opcode, 32'd1);
        check_int("staged depends mask reaches push port", push_depends_mask, 32'b0101);
        check_int("staged src base reaches push port", push_src_base, 32'd10);
        check_int("staged dst base reaches push port", push_dst_base, 32'd20);
        check_int("staged row len reaches push port", push_row_len, 32'd8);
        check_int("staged row count reaches push port", push_row_count, 32'd2);
        check_int("staged burst len reaches push port", push_burst_len, 32'd4);
        check_int("staged matrix m reaches push port", push_matrix_m, 32'd5);
        check_int("staged matrix n reaches push port", push_matrix_n, 32'd6);
        check_int("staged matrix k reaches push port", push_matrix_k, 32'd7);

        axi_read(REG_OPCODE, readback);
        check_int("read back opcode register", readback, 32'd1);
        axi_read(REG_SRC_DEPTH, readback);
        check_int("read back src depth register", readback, 32'd100);

        push_tag = 2'd2;
        check_bit("push valid is low before ctrl is written", push_valid, 1'b0);
        s_axi_awaddr = REG_CTRL; s_axi_awvalid = 1'b1;
        s_axi_wdata = 32'd1; s_axi_wstrb = 4'hF; s_axi_wvalid = 1'b1;
        s_axi_bready = 1'b1;
        @(negedge clk);
        check_bit("ctrl write pulses push valid for one cycle", push_valid, 1'b1);
        s_axi_awvalid = 1'b0; s_axi_wvalid = 1'b0;
        @(negedge clk);
        check_bit("push valid drops the cycle after", push_valid, 1'b0);
        s_axi_bready = 1'b0;
        axi_read(REG_PUSH_TAG, readback);
        check_int("push tag register reflects the assigned tag", readback, 32'd2);

        idle = 1'b0;
        axi_read(REG_STATUS, readback);
        check_int("status reflects a non idle pipeline", readback[0], 32'd0);
        idle = 1'b1;

        done_mask = 4'b0101;
        @(negedge clk);
        done_mask = {CMD_SLOTS{1'b0}};
        axi_read(REG_DONE_MASK, readback);
        check_int("done mask register latches completed tags", readback, 32'b0101);
        axi_read(REG_IRQ_STATUS, readback);
        check_int("irq status done bit sets when a command completes", readback[0], 32'd1);
        check_bit("irq line stays low while irq enable is clear", irq, 1'b0);

        axi_write(REG_IRQ_ENABLE, 32'd1);
        done_mask = 4'b0010;
        @(negedge clk);
        done_mask = {CMD_SLOTS{1'b0}};
        check_bit("irq line asserts once the done interrupt is enabled", irq, 1'b1);

        axi_write(REG_DONE_MASK, 32'b0010);
        axi_read(REG_DONE_MASK, readback);
        check_int("write one to clear only clears the targeted bit", readback, 32'b0101);

        axi_write(REG_IRQ_STATUS, 32'b01);
        axi_read(REG_IRQ_STATUS, readback);
        check_int("clearing irq status done bit", readback[0], 32'd0);
        check_bit("irq line deasserts once its status bit is cleared", irq, 1'b0);

        error = 1'b1;
        error_tag = 2'd3;
        @(negedge clk);
        error = 1'b0;
        axi_read(REG_ERROR_TAG, readback);
        check_int("error tag register captures the failing tag", readback, 32'd3);
        axi_read(REG_IRQ_STATUS, readback);
        check_int("irq status error bit sets on a resource error", readback[1], 32'd1);

        axi_write(REG_DONE_MASK, 32'hF);
        axi_write(REG_IRQ_STATUS, 32'h3);

        rst_n = 0;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        axi_read(REG_OPCODE, readback);
        check_int("reset clears staged registers", readback, 32'd0);
        axi_write(REG_OPCODE, 32'd2);
        axi_read(REG_OPCODE, readback);
        check_int("register writes work correctly after reset", readback, 32'd2);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
