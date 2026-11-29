`timescale 1ns/1ps

// Unit level checks for pe.v covering signed MAC, accumulator clear, and reset behavior.
module pe_tb;

    localparam ACT_WIDTH = 8;
    localparam WGT_WIDTH = 8;
    localparam ACC_WIDTH = 32;

    reg clk;
    reg rst_n;
    reg acc_clear;
    reg valid_in;
    reg signed [ACT_WIDTH-1:0] act_in;
    reg signed [WGT_WIDTH-1:0] wgt_in;

    wire valid_out;
    wire signed [ACT_WIDTH-1:0] act_out;
    wire signed [WGT_WIDTH-1:0] wgt_out;
    wire signed [ACC_WIDTH-1:0] acc_out;

    pe #(
        .ACT_WIDTH (ACT_WIDTH),
        .WGT_WIDTH (WGT_WIDTH),
        .ACC_WIDTH (ACC_WIDTH)
    ) dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .acc_clear (acc_clear),
        .valid_in  (valid_in),
        .act_in    (act_in),
        .wgt_in    (wgt_in),
        .valid_out (valid_out),
        .act_out   (act_out),
        .wgt_out   (wgt_out),
        .acc_out   (acc_out)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    integer errors;

    task step(input v, input signed [ACT_WIDTH-1:0] a, input signed [WGT_WIDTH-1:0] w, input c);
        begin
            valid_in  = v;
            act_in    = a;
            wgt_in    = w;
            acc_clear = c;
            @(negedge clk);
        end
    endtask

    task check_acc(input integer id, input signed [ACC_WIDTH-1:0] expected);
        begin
            if (acc_out !== expected) begin
                $display("FAIL[%0d]: acc_out = %0d, expected %0d", id, acc_out, expected);
                errors = errors + 1;
            end else begin
                $display("PASS[%0d]: acc_out = %0d", id, acc_out);
            end
        end
    endtask

    task check_passthrough(input integer id, input exp_valid, input signed [ACT_WIDTH-1:0] exp_act, input signed [WGT_WIDTH-1:0] exp_wgt);
        begin
            if (valid_out !== exp_valid || act_out !== exp_act || wgt_out !== exp_wgt) begin
                $display("FAIL[%0d]: valid_out/act_out/wgt_out = %b/%0d/%0d, expected %b/%0d/%0d",
                          id, valid_out, act_out, wgt_out, exp_valid, exp_act, exp_wgt);
                errors = errors + 1;
            end else begin
                $display("PASS[%0d]: valid_out/act_out/wgt_out = %b/%0d/%0d", id, valid_out, act_out, wgt_out);
            end
        end
    endtask

    initial begin
        errors = 0;

        rst_n = 0; acc_clear = 0; valid_in = 0; act_in = 0; wgt_in = 0;
        @(negedge clk);
        @(negedge clk);
        check_acc(0, 32'sd0);
        check_passthrough(0, 1'b0, 8'sd0, 8'sd0);
        rst_n = 1;

        step(1, 8'sd5, 8'sd3, 0);
        check_acc(1, 32'sd15);
        check_passthrough(1, 1'b1, 8'sd5, 8'sd3);

        step(1, 8'sd2, 8'sd4, 0);
        check_acc(2, 32'sd23);

        step(1, -8'sd3, 8'sd4, 0);
        check_acc(3, 32'sd11);

        step(0, 8'sd99, 8'sd99, 1);
        check_acc(4, 32'sd0);

        step(1, -8'sd5, -8'sd6, 0);
        check_acc(5, 32'sd30);

        step(1, 8'sd7, 8'sd7, 1);
        check_acc(6, 32'sd0);

        step(1, 8'sd10, 8'sd10, 0);
        check_acc(7, 32'sd100);

        step(1, -8'sd4, 8'sd5, 0);
        check_acc(8, 32'sd80);

        valid_in = 1'b0;
        rst_n    = 1'b0;
        @(negedge clk);
        check_acc(9, 32'sd0);
        check_passthrough(9, 1'b0, 8'sd0, 8'sd0);
        rst_n = 1;
        @(negedge clk);

        step(1, 8'sd6, 8'sd6, 0);
        check_acc(10, 32'sd36);
        check_passthrough(10, 1'b1, 8'sd6, 8'sd6);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
