`timescale 1ns/1ps

// Checks memory_arbiter single requester grants, round robin fairness under contention, and reset behavior.
module memory_arbiter_tb;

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

    reg rst_n, req_a, req_b;
    wire grant_a, grant_b;

    memory_arbiter dut (
        .clk(clk), .rst_n(rst_n),
        .req_a(req_a), .req_b(req_b),
        .grant_a(grant_a), .grant_b(grant_b));

    integer a_grants, b_grants, i;

    initial begin
        errors = 0;
        rst_n=0; req_a=0; req_b=0;
        @(negedge clk);
        rst_n=1;
        @(negedge clk);

        req_a=1; req_b=0;
        #1;
        check_bit("only a requests grants a", grant_a, 1'b1);
        check_bit("only a requests does not grant b", grant_b, 1'b0);

        req_a=0; req_b=1;
        #1;
        check_bit("only b requests grants b", grant_b, 1'b1);
        check_bit("only b requests does not grant a", grant_a, 1'b0);

        req_a=0; req_b=0;
        #1;
        check_bit("neither requests grants a", grant_a, 1'b0);
        check_bit("neither requests grants b", grant_b, 1'b0);

        req_a=1; req_b=1;
        #1;
        check_bit("first contested cycle grants a (reset priority)", grant_a, 1'b1);
        check_bit("first contested cycle does not grant b", grant_b, 1'b0);
        @(negedge clk);
        #1;
        check_bit("second contested cycle grants b", grant_b, 1'b1);
        check_bit("second contested cycle does not grant a", grant_a, 1'b0);
        @(negedge clk);
        #1;
        check_bit("third contested cycle grants a again", grant_a, 1'b1);

        a_grants = 0; b_grants = 0;
        for (i = 0; i < 20; i = i + 1) begin
            if (grant_a) a_grants = a_grants + 1;
            if (grant_b) b_grants = b_grants + 1;
            @(negedge clk);
            #1;
        end
        if (a_grants == 0 || b_grants == 0) begin
            $display("FAIL: starvation detected under sustained contention, a_grants=%0d b_grants=%0d", a_grants, b_grants);
            errors = errors + 1;
        end else begin
            $display("PASS: no starvation under sustained contention, a_grants=%0d b_grants=%0d", a_grants, b_grants);
        end

        req_a=0; req_b=0;
        rst_n=0;
        @(negedge clk);
        rst_n=1;
        @(negedge clk);
        req_a=1; req_b=1;
        #1;
        check_bit("priority resets to a first after reset", grant_a, 1'b1);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
