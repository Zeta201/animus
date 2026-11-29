`timescale 1ns/1ps

// Checks double_buffer write to inactive buffer, read from active buffer, safe and unsafe swap handling, address validation, and reset behavior.
module double_buffer_tb;

    reg clk = 0;
    always #5 clk = ~clk;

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

    task check_int(input [511:0] label, input signed [63:0] got, input signed [63:0] expected);
        begin
            if (got !== expected) begin
                $display("FAIL: %0s = %0d, expected %0d", label, got, expected);
                errors = errors + 1;
            end else begin
                $display("PASS: %0s = %0d", label, got);
            end
        end
    endtask

    reg rst_n;
    reg wr_en; reg [7:0] wr_addr; reg signed [7:0] wr_data;
    reg rd_en; reg [7:0] rd_addr;
    wire signed [7:0] rd_data;
    wire rd_valid;
    reg swap_req;
    wire swap_done, swap_busy, active_sel, error;

    double_buffer #(.DATA_WIDTH(8), .ADDR_WIDTH(8), .DEPTH(200)) dut (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data), .rd_valid(rd_valid),
        .swap_req(swap_req), .swap_done(swap_done), .swap_busy(swap_busy), .active_sel(active_sel),
        .error(error));

    task do_write(input [7:0] addr, input signed [7:0] data);
        begin wr_en=1; wr_addr=addr; wr_data=data; @(negedge clk); wr_en=0; end
    endtask
    task do_read(input [7:0] addr);
        begin rd_en=1; rd_addr=addr; @(negedge clk); rd_en=0; end
    endtask

    initial begin
        errors = 0;
        rst_n=0; wr_en=0; wr_addr=0; wr_data=0; rd_en=0; rd_addr=0; swap_req=0;
        @(negedge clk);
        check_bit("reset active_sel", active_sel, 1'b0);
        rst_n=1;
        @(negedge clk);

        do_write(8'd5, 8'sd99);
        do_read(8'd5);
        check_bit("read sees the active buffer, not the write that just targeted the inactive one", (rd_data === 8'sd99), 1'b0);

        do_write(8'd0, 8'sd10);
        do_write(8'd1, 8'sd20);

        swap_req=1;
        @(negedge clk);
        swap_req=0;
        check_bit("swap succeeds when no read is in flight", swap_done, 1'b1);
        check_bit("swap_busy is not asserted on a safe swap", swap_busy, 1'b0);
        check_bit("active_sel flips after a safe swap", active_sel, 1'b1);

        do_read(8'd0);
        check_int("newly active buffer exposes the data loaded while inactive", rd_data, 64'sd10);
        do_read(8'd1);
        check_int("second loaded element is also visible after swap", rd_data, 64'sd20);

        do_write(8'd0, 8'sd77);
        rd_en=1; rd_addr=8'd0;
        swap_req=1;
        @(negedge clk);
        rd_en=0; swap_req=0;
        check_bit("swap is deferred while a read is in flight", swap_busy, 1'b1);
        check_bit("swap_done is not asserted on an unsafe swap", swap_done, 1'b0);
        check_bit("active_sel does not change on a deferred swap", active_sel, 1'b1);
        check_int("in flight read still targets the active buffer", rd_data, 64'sd10);

        do_read(8'd0);
        check_int("deferred swap write did not corrupt the active buffer", rd_data, 64'sd10);

        swap_req=1;
        @(negedge clk);
        swap_req=0;
        check_bit("retried swap succeeds once no read is in flight", swap_done, 1'b1);
        check_bit("active_sel flips back on the retried swap", active_sel, 1'b0);
        do_read(8'd0);
        check_int("the data written while buffer 0 was inactive is now visible", rd_data, 64'sd77);

        wr_en=1; wr_addr=8'd250; wr_data=8'sd1;
        @(negedge clk);
        wr_en=0;
        check_bit("out of range write raises error", error, 1'b1);

        rst_n = 0;
        @(negedge clk);
        check_bit("reset clears rd_valid", rd_valid, 1'b0);
        check_bit("reset returns active_sel to buffer 0", active_sel, 1'b0);
        rst_n = 1;
        @(negedge clk);
        do_read(8'd0);
        check_int("buffer contents survive reset", rd_data, 64'sd77);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
