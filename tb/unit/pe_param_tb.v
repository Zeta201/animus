`timescale 1ns/1ps

// Checks pe.v at non default widths, INT8 extremes, and deliberate accumulator overflow and underflow wraparound.
module pe_param_tb;

    integer errors;
    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n_d, acc_clear_d, valid_in_d;
    reg signed [7:0] act_d, wgt_d;
    wire signed [31:0] acc_d;

    pe #(.ACT_WIDTH(8), .WGT_WIDTH(8), .ACC_WIDTH(32)) dut_default (
        .clk(clk), .rst_n(rst_n_d), .acc_clear(acc_clear_d), .valid_in(valid_in_d),
        .act_in(act_d), .wgt_in(wgt_d),
        .valid_out(), .act_out(), .wgt_out(), .acc_out(acc_d));

    task step_d(input v, input signed [7:0] a, input signed [7:0] w, input c);
        begin
            valid_in_d = v; act_d = a; wgt_d = w; acc_clear_d = c;
            @(negedge clk);
        end
    endtask

    reg rst_n_s, acc_clear_s, valid_in_s;
    reg signed [3:0] act_s, wgt_s;
    wire signed [7:0] acc_s;

    pe #(.ACT_WIDTH(4), .WGT_WIDTH(4), .ACC_WIDTH(8)) dut_small (
        .clk(clk), .rst_n(rst_n_s), .acc_clear(acc_clear_s), .valid_in(valid_in_s),
        .act_in(act_s), .wgt_in(wgt_s),
        .valid_out(), .act_out(), .wgt_out(), .acc_out(acc_s));

    task step_s(input v, input signed [3:0] a, input signed [3:0] w, input c);
        begin
            valid_in_s = v; act_s = a; wgt_s = w; acc_clear_s = c;
            @(negedge clk);
        end
    endtask

    reg rst_n_l, acc_clear_l, valid_in_l;
    reg signed [15:0] act_l, wgt_l;
    wire signed [39:0] acc_l;

    pe #(.ACT_WIDTH(16), .WGT_WIDTH(16), .ACC_WIDTH(40)) dut_large (
        .clk(clk), .rst_n(rst_n_l), .acc_clear(acc_clear_l), .valid_in(valid_in_l),
        .act_in(act_l), .wgt_in(wgt_l),
        .valid_out(), .act_out(), .wgt_out(), .acc_out(acc_l));

    task step_l(input v, input signed [15:0] a, input signed [15:0] w, input c);
        begin
            valid_in_l = v; act_l = a; wgt_l = w; acc_clear_l = c;
            @(negedge clk);
        end
    endtask

    task check(input [511:0] label, input signed [63:0] got, input signed [63:0] expected);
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

        rst_n_d = 0; acc_clear_d = 0; valid_in_d = 0; act_d = 0; wgt_d = 0;
        @(negedge clk); @(negedge clk);
        rst_n_d = 1;

        step_d(1, -128, -128, 0);
        check("default: -128 * -128", acc_d, 64'sd16384);

        step_d(0, 0, 0, 1);
        step_d(1, -128, 8'sd127, 0);
        check("default: -128 * 127", acc_d, -64'sd16256);

        step_d(0, 0, 0, 1);
        step_d(1, 8'sd127, 8'sd127, 0);
        check("default: 127 * 127", acc_d, 64'sd16129);

        step_d(0, 0, 0, 1);
        step_d(1, 8'sd5, 8'sd5, 0);
        step_d(1, 8'sd5, 8'sd5, 0);
        step_d(1, 8'sd5, 8'sd5, 0);
        step_d(1, 8'sd5, 8'sd5, 0);
        check("default: repeated positive accumulation", acc_d, 64'sd100);

        step_d(0, 0, 0, 1);
        step_d(1, 8'sd5, -8'sd5, 0);
        step_d(1, 8'sd5, -8'sd5, 0);
        step_d(1, 8'sd5, -8'sd5, 0);
        step_d(1, 8'sd5, -8'sd5, 0);
        check("default: repeated negative accumulation", acc_d, -64'sd100);

        step_d(0, 0, 0, 1);
        step_d(1, 8'sd5, 8'sd5, 0);
        step_d(1, 8'sd5, 8'sd5, 0);
        step_d(1, 8'sd5, -8'sd2, 0);
        step_d(1, 8'sd1, 8'sd5, 0);
        check("default: mixed-sign accumulation", acc_d, 64'sd45);

        rst_n_s = 0; acc_clear_s = 0; valid_in_s = 0; act_s = 0; wgt_s = 0;
        @(negedge clk); @(negedge clk);
        rst_n_s = 1;

        step_s(1, 4'sd7, 4'sd7, 0);
        check("small: overflow step 1", acc_s, 64'sd49);
        step_s(1, 4'sd7, 4'sd7, 0);
        check("small: overflow step 2", acc_s, 64'sd98);
        step_s(1, 4'sd7, 4'sd7, 0);
        check("small: overflow step 3 wraps", acc_s, -64'sd109);

        step_s(0, 0, 0, 1);
        step_s(1, -8, 4'sd7, 0);
        check("small: underflow step 1", acc_s, -64'sd56);
        step_s(1, -8, 4'sd7, 0);
        check("small: underflow step 2", acc_s, -64'sd112);
        step_s(1, -8, 4'sd7, 0);
        check("small: underflow step 3 wraps", acc_s, 64'sd88);

        step_s(0, 0, 0, 1);
        step_s(1, -8, -8, 0);
        check("small: -8 * -8", acc_s, 64'sd64);

        rst_n_l = 0; acc_clear_l = 0; valid_in_l = 0; act_l = 0; wgt_l = 0;
        @(negedge clk); @(negedge clk);
        rst_n_l = 1;

        step_l(1, 16'sd1000, -16'sd2000, 0);
        check("large: 1000 * -2000", acc_l, -64'sd2000000);
        step_l(1, 16'sd1000, -16'sd2000, 0);
        check("large: accumulated twice", acc_l, -64'sd4000000);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
