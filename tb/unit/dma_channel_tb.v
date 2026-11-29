`timescale 1ns/1ps

// unit level checks for dma_channel.v covering linear transfer, strided transfer, burst yielding, bus contention, zero length and out of range errors, and reset recovery
module dma_channel_tb;

    localparam DATA_WIDTH  = 8;
    localparam ADDR_WIDTH  = 8;
    localparam MAX_ROW_LEN = 16;
    localparam MAX_ROWS    = 8;
    localparam MAX_BURST   = 8;

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n, start;
    reg [$clog2(MAX_ROW_LEN+1)-1:0] row_len;
    reg [$clog2(MAX_ROWS+1)-1:0]    row_count;
    reg [ADDR_WIDTH-1:0] src_base, dst_base, src_stride, dst_stride;
    reg [$clog2(MAX_BURST+1)-1:0] burst_len;
    reg [ADDR_WIDTH-1:0] src_depth, dst_depth;
    wire busy, done, error;
    wire [2:0] error_code;
    wire bus_req;
    reg  bus_gnt;
    wire src_en;
    wire [ADDR_WIDTH-1:0] src_addr;
    reg  [DATA_WIDTH-1:0] src_rd_data;
    reg  src_rd_valid;
    wire dst_en, dst_we;
    wire [ADDR_WIDTH-1:0] dst_addr;
    wire [DATA_WIDTH-1:0] dst_wr_data;

    dma_channel #(
        .DATA_WIDTH  (DATA_WIDTH),
        .ADDR_WIDTH  (ADDR_WIDTH),
        .MAX_ROW_LEN (MAX_ROW_LEN),
        .MAX_ROWS    (MAX_ROWS),
        .MAX_BURST   (MAX_BURST)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .row_len(row_len), .row_count(row_count),
        .src_base(src_base), .dst_base(dst_base),
        .src_stride(src_stride), .dst_stride(dst_stride),
        .burst_len(burst_len), .src_depth(src_depth), .dst_depth(dst_depth),
        .busy(busy), .done(done), .error(error), .error_code(error_code),
        .bus_req(bus_req), .bus_gnt(bus_gnt),
        .src_en(src_en), .src_addr(src_addr), .src_rd_data(src_rd_data), .src_rd_valid(src_rd_valid),
        .dst_en(dst_en), .dst_we(dst_we), .dst_addr(dst_addr), .dst_wr_data(dst_wr_data)
    );

    // a simple one cycle registered read latency source memory and a destination memory, modeling the external and on-chip sides
    reg [DATA_WIDTH-1:0] src_mem [0:255];
    reg [DATA_WIDTH-1:0] dst_mem [0:255];
    reg always_grant;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            src_rd_valid <= 1'b0;
            src_rd_data  <= {DATA_WIDTH{1'b0}};
        end else begin
            #1;
            src_rd_valid <= src_en && bus_gnt;
            if (src_en && bus_gnt) src_rd_data <= src_mem[src_addr];
        end
    end

    always @(posedge clk) begin
        #1;
        if (dst_en && dst_we) dst_mem[dst_addr] <= dst_wr_data;
    end

    always @(*) bus_gnt = always_grant ? bus_req : 1'b0;

    integer errors;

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

    integer i;

    task run_transfer(
        input [ADDR_WIDTH-1:0] sb, input [ADDR_WIDTH-1:0] db,
        input [ADDR_WIDTH-1:0] ss, input [ADDR_WIDTH-1:0] ds,
        input [$clog2(MAX_ROW_LEN+1)-1:0] rl, input [$clog2(MAX_ROWS+1)-1:0] rc,
        input [$clog2(MAX_BURST+1)-1:0] bl,
        input [ADDR_WIDTH-1:0] sdepth, input [ADDR_WIDTH-1:0] ddepth
    );
        begin
            src_base = sb; dst_base = db; src_stride = ss; dst_stride = ds;
            row_len = rl; row_count = rc; burst_len = bl;
            src_depth = sdepth; dst_depth = ddepth;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;
            wait (done || error);
            @(negedge clk);
        end
    endtask

    initial begin
        errors = 0;
        rst_n = 0; start = 0; row_len = 0; row_count = 0;
        src_base = 0; dst_base = 0; src_stride = 0; dst_stride = 0;
        burst_len = 0; src_depth = 0; dst_depth = 0;
        always_grant = 1'b1;
        for (i = 0; i < 256; i = i + 1) begin
            src_mem[i] = i[7:0] + 8'd1;
            dst_mem[i] = 8'hxx;
        end
        @(negedge clk);
        check_bit("reset: busy", busy, 1'b0);
        check_bit("reset: done", done, 1'b0);
        check_bit("reset: error", error, 1'b0);
        check_bit("reset: bus_req", bus_req, 1'b0);
        rst_n = 1;
        @(negedge clk);

        run_transfer(8'd0, 8'd0, 8'd0, 8'd0, 4, 1, 4, 8'd200, 8'd200);
        check_bit("linear transfer: no error", error, 1'b0);
        check_bit("linear transfer: busy returns low", busy, 1'b0);
        check_int("linear transfer: dst[0]", dst_mem[0], src_mem[0]);
        check_int("linear transfer: dst[1]", dst_mem[1], src_mem[1]);
        check_int("linear transfer: dst[2]", dst_mem[2], src_mem[2]);
        check_int("linear transfer: dst[3]", dst_mem[3], src_mem[3]);

        run_transfer(8'd10, 8'd50, 8'd5, 8'd2, 2, 3, 8, 8'd200, 8'd200);
        check_bit("strided transfer: no error", error, 1'b0);
        check_int("strided transfer: row0 col0", dst_mem[50], src_mem[10]);
        check_int("strided transfer: row0 col1", dst_mem[51], src_mem[11]);
        check_int("strided transfer: row1 col0", dst_mem[52], src_mem[15]);
        check_int("strided transfer: row1 col1", dst_mem[53], src_mem[16]);
        check_int("strided transfer: row2 col0", dst_mem[54], src_mem[20]);
        check_int("strided transfer: row2 col1", dst_mem[55], src_mem[21]);

        row_len = 0; row_count = 1; src_base = 0; dst_base = 0; src_stride = 0; dst_stride = 0;
        burst_len = 4; src_depth = 200; dst_depth = 200;
        start = 1'b1; @(negedge clk); start = 1'b0;
        wait (error || done);
        check_int("zero length rejected: error_code", error_code, 32'd1);
        @(negedge clk);
        check_bit("zero length rejected: busy returns low", busy, 1'b0);

        run_transfer(8'd0, 8'd0, 8'd0, 8'd0, 10, 1, 4, 8'd5, 8'd200);
        check_bit("out of range source raises error", error, 1'b1);
        check_int("out of range source: error_code", error_code, 32'd2);
        check_bit("out of range source: busy returns low", busy, 1'b0);

        run_transfer(8'd0, 8'd0, 8'd0, 8'd0, 6, 1, 6, 8'd200, 8'd200);
        check_bit("recovery after error, valid transfer succeeds", error, 1'b0);
        check_int("recovery after error: dst[5]", dst_mem[5], src_mem[5]);

        for (i = 0; i < 256; i = i + 1) dst_mem[i] = 8'hxx;
        row_len = 9; row_count = 1; burst_len = 3; src_base = 0; dst_base = 0;
        src_stride = 0; dst_stride = 0; src_depth = 200; dst_depth = 200;
        start = 1'b1; @(negedge clk); start = 1'b0;
        repeat (2) @(negedge clk);
        check_bit("burst grouping: requesting during first burst", bus_req, 1'b1);
        begin : burst_watch
            integer streak, max_streak;
            streak = 0; max_streak = 0;
            while (!done) begin
                @(negedge clk);
                if (!bus_req) streak = streak + 1;
                else streak = 0;
                if (streak > max_streak) max_streak = streak;
            end
            check_bit("burst grouping: a real yield holds the request low over a cycle", (max_streak >= 2), 1'b1);
        end
        @(negedge clk);
        check_int("burst grouping: full transfer still lands correctly dst[8]", dst_mem[8], src_mem[8]);

        always_grant = 1'b0;
        row_len = 3; row_count = 1; burst_len = 3; src_base = 0; dst_base = 0;
        src_stride = 0; dst_stride = 0; src_depth = 200; dst_depth = 200;
        start = 1'b1; @(negedge clk); start = 1'b0;
        repeat (2) @(negedge clk);
        check_bit("withheld grant: channel keeps requesting", bus_req, 1'b1);
        check_bit("withheld grant: busy stays high while waiting for the bus", busy, 1'b1);
        repeat (3) @(negedge clk);
        always_grant = 1'b1;
        wait (done);
        @(negedge clk);
        check_int("withheld grant: transfer still completes correctly dst[2]", dst_mem[2], src_mem[2]);

        always_grant = 1'b1;
        row_len = 4; row_count = 1; burst_len = 4; src_base = 0; dst_base = 0;
        src_stride = 0; dst_stride = 0; src_depth = 200; dst_depth = 200;
        start = 1'b1; @(negedge clk); start = 1'b0;
        repeat (2) @(negedge clk);
        check_bit("reset mid transfer clears busy", busy, 1'b1);
        rst_n = 0;
        @(negedge clk);
        check_bit("reset mid transfer: busy cleared", busy, 1'b0);
        rst_n = 1;
        @(negedge clk);
        run_transfer(8'd0, 8'd0, 8'd0, 8'd0, 4, 1, 4, 8'd200, 8'd200);
        check_bit("valid transfer after mid transfer reset succeeds", error, 1'b0);
        check_int("valid transfer after reset: dst[3]", dst_mem[3], src_mem[3]);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
