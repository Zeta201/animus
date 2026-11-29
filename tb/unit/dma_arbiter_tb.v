`timescale 1ns/1ps

// unit level checks for dma_arbiter.v covering single requester passthrough, round robin rotation under full contention, fairness under partial contention, and reset
module dma_arbiter_tb;

    localparam NUM_REQ = 4;

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n;
    reg [NUM_REQ-1:0] req;
    wire [NUM_REQ-1:0] grant;

    dma_arbiter #(.NUM_REQ(NUM_REQ)) dut (
        .clk(clk), .rst_n(rst_n), .req(req), .grant(grant)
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

    integer i;
    integer grants0, grants1, grants2, grants3;

    initial begin
        errors = 0;
        rst_n = 0; req = 0;
        @(negedge clk);
        check_int("reset: grant", grant, 0);
        rst_n = 1;
        @(negedge clk);

        req = 4'b0001;
        #1;
        check_int("only requester 0 requests, grant", grant, 4'b0001);

        req = 4'b0100;
        #1;
        check_int("only requester 2 requests, grant", grant, 4'b0100);

        req = 4'b0000;
        #1;
        check_int("nobody requests, grant", grant, 4'b0000);

        rst_n = 0; @(negedge clk); rst_n = 1; @(negedge clk);
        req = 4'b1111;
        #1;
        check_int("all four contend, first grant starts at requester 0", grant, 4'b0001);
        @(negedge clk); #1;
        check_int("all four contend, second grant moves to requester 1", grant, 4'b0010);
        @(negedge clk); #1;
        check_int("all four contend, third grant moves to requester 2", grant, 4'b0100);
        @(negedge clk); #1;
        check_int("all four contend, fourth grant moves to requester 3", grant, 4'b1000);
        @(negedge clk); #1;
        check_int("all four contend, fifth grant wraps back to requester 0", grant, 4'b0001);
        req = 4'b0000;
        @(negedge clk);

        rst_n = 0; @(negedge clk); rst_n = 1; @(negedge clk);
        req = 4'b1010;
        grants0 = 0; grants1 = 0; grants2 = 0; grants3 = 0;
        for (i = 0; i < 20; i = i + 1) begin
            @(negedge clk);
            if (grant[0]) grants0 = grants0 + 1;
            if (grant[1]) grants1 = grants1 + 1;
            if (grant[2]) grants2 = grants2 + 1;
            if (grant[3]) grants3 = grants3 + 1;
        end
        check_int("partial contention, non requester 0 stays at zero", grants0, 0);
        check_int("partial contention, non requester 2 stays at zero", grants2, 0);
        check_int("partial contention, requester 1 gets its fair half", grants1, 10);
        check_int("partial contention, requester 3 gets its fair half", grants3, 10);
        req = 4'b0000;
        @(negedge clk);

        rst_n = 0; @(negedge clk); rst_n = 1; @(negedge clk);
        req = 4'b1111;
        grants0 = 0; grants1 = 0; grants2 = 0; grants3 = 0;
        for (i = 0; i < 20; i = i + 1) begin
            @(negedge clk);
            if (grant[0]) grants0 = grants0 + 1;
            if (grant[1]) grants1 = grants1 + 1;
            if (grant[2]) grants2 = grants2 + 1;
            if (grant[3]) grants3 = grants3 + 1;
        end
        check_int("sustained four way contention, requester 0 not starved", grants0, 5);
        check_int("sustained four way contention, requester 1 not starved", grants1, 5);
        check_int("sustained four way contention, requester 2 not starved", grants2, 5);
        check_int("sustained four way contention, requester 3 not starved", grants3, 5);
        req = 4'b0000;

        rst_n = 0;
        #1;
        check_int("reset mid contention clears grant", grant, 0);
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        req = 4'b1111;
        #1;
        check_int("priority restarts at requester 0 after reset", grant, 4'b0001);
        req = 4'b0000;

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
