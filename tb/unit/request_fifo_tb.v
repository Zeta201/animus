`timescale 1ns/1ps

// Unit level checks for request_fifo.v covering reset, enqueue/dequeue ordering, full/empty, simultaneous enqueue and dequeue, backpressure, wraparound and reset with pending entries.
module request_fifo_tb;

    localparam DATA_WIDTH = 8;
    localparam DEPTH      = 4;

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n;
    reg wr_valid;
    reg [DATA_WIDTH-1:0] wr_data;
    wire wr_ready;
    wire rd_valid;
    wire [DATA_WIDTH-1:0] rd_data;
    reg rd_ready;
    wire full, empty;
    wire [2:0] count;

    request_fifo #(
        .DATA_WIDTH (DATA_WIDTH),
        .DEPTH      (DEPTH)
    ) dut (
        .clk      (clk),
        .rst_n    (rst_n),
        .wr_valid (wr_valid),
        .wr_data  (wr_data),
        .wr_ready (wr_ready),
        .rd_valid (rd_valid),
        .rd_data  (rd_data),
        .rd_ready (rd_ready),
        .full     (full),
        .empty    (empty),
        .count    (count)
    );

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

    task push(input [DATA_WIDTH-1:0] d);
        begin
            wr_valid = 1'b1;
            wr_data  = d;
            @(negedge clk);
            wr_valid = 1'b0;
        end
    endtask

    initial begin
        errors = 0;
        rst_n = 0; wr_valid = 0; wr_data = 0; rd_ready = 0;
        @(negedge clk);
        check_bit("reset: empty", empty, 1'b1);
        check_bit("reset: full", full, 1'b0);
        check_int("reset: count", count, 32'd0);
        check_bit("reset: rd_valid", rd_valid, 1'b0);
        check_bit("reset: wr_ready", wr_ready, 1'b1);
        rst_n = 1;
        @(negedge clk);

        push(8'd10);
        check_bit("after one push: not empty", empty, 1'b0);
        check_int("after one push: count", count, 32'd1);
        check_bit("after one push: rd_valid", rd_valid, 1'b1);
        check_int("after one push: rd_data", rd_data, 32'd10);

        rd_ready = 1'b1;
        @(negedge clk);
        rd_ready = 1'b0;
        check_bit("after one pop: empty again", empty, 1'b1);
        check_int("after one pop: count", count, 32'd0);

        push(8'd1); push(8'd2); push(8'd3); push(8'd4);
        check_bit("after four pushes on DEPTH=4: full", full, 1'b1);
        check_bit("after four pushes: wr_ready low", wr_ready, 1'b0);
        check_int("after four pushes: count", count, 32'd4);

        wr_valid = 1'b1; wr_data = 8'd99;
        @(negedge clk);
        wr_valid = 1'b0;
        check_int("push while full does not increase count", count, 32'd4);

        check_int("drain order: first out is first in", rd_data, 32'd1);
        rd_ready = 1'b1; @(negedge clk);
        check_int("drain order: second out", rd_data, 32'd2);
        @(negedge clk);
        check_int("drain order: third out", rd_data, 32'd3);
        @(negedge clk);
        check_int("drain order: fourth out", rd_data, 32'd4);
        @(negedge clk);
        rd_ready = 1'b0;
        check_bit("fully drained: empty", empty, 1'b1);
        check_int("fully drained: count", count, 32'd0);

        push(8'd21); push(8'd22);
        check_int("two pushed after drain: count", count, 32'd2);
        wr_valid = 1'b1; wr_data = 8'd23;
        rd_ready = 1'b1;
        check_int("simultaneous enqueue/dequeue: oldest visible before edge", rd_data, 32'd21);
        @(negedge clk);
        wr_valid = 1'b0; rd_ready = 1'b0;
        check_int("simultaneous enqueue/dequeue: count unchanged", count, 32'd2);
        check_int("simultaneous enqueue/dequeue: next read is second pushed", rd_data, 32'd22);

        rd_ready = 1'b1; @(negedge clk);
        check_int("after draining: next read is the one enqueued during overlap", rd_data, 32'd23);
        @(negedge clk);
        rd_ready = 1'b0;
        check_bit("drained again: empty", empty, 1'b1);

        push(8'd1); rd_ready = 1'b1; @(negedge clk); rd_ready = 1'b0;
        push(8'd2); rd_ready = 1'b1; @(negedge clk); rd_ready = 1'b0;
        push(8'd3); rd_ready = 1'b1; @(negedge clk); rd_ready = 1'b0;
        push(8'd4); push(8'd5); push(8'd6);
        check_int("wraparound: count after pointer wrap", count, 32'd3);
        check_int("wraparound: first element is still correct", rd_data, 32'd4);
        rd_ready = 1'b1; @(negedge clk);
        check_int("wraparound: second element", rd_data, 32'd5);
        @(negedge clk);
        check_int("wraparound: third element", rd_data, 32'd6);
        @(negedge clk);
        rd_ready = 1'b0;
        check_bit("wraparound: drained to empty", empty, 1'b1);

        push(8'd77); push(8'd78);
        check_int("pending entries before reset", count, 32'd2);
        rst_n = 0;
        @(negedge clk);
        check_bit("reset with pending entries: empty", empty, 1'b1);
        check_int("reset with pending entries: count", count, 32'd0);
        check_bit("reset with pending entries: wr_ready", wr_ready, 1'b1);
        rst_n = 1;
        @(negedge clk);

        push(8'd55);
        check_int("fresh push after reset recovers correctly", rd_data, 32'd55);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
