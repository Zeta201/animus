`timescale 1ns/1ps

// Drives a 2x2 matrix multiply through pe_array and checks the accumulators against the expected product.
module pe_array_tb;

    localparam ARRAY_ROWS = 2;
    localparam ARRAY_COLS = 2;
    localparam ACT_WIDTH  = 8;
    localparam WGT_WIDTH  = 8;
    localparam ACC_WIDTH  = 32;

    reg                                             clk;
    reg                                             rst_n;
    reg                                             acc_clear;
    reg                                             valid_in;
    reg  signed [ARRAY_ROWS*ACT_WIDTH-1:0]          act_in_flat;
    reg  signed [ARRAY_COLS*WGT_WIDTH-1:0]          wgt_in_flat;
    wire signed [ARRAY_ROWS*ARRAY_COLS*ACC_WIDTH-1:0] acc_out_flat;

    pe_array #(
        .ARRAY_ROWS (ARRAY_ROWS),
        .ARRAY_COLS (ARRAY_COLS),
        .ACT_WIDTH  (ACT_WIDTH),
        .WGT_WIDTH  (WGT_WIDTH),
        .ACC_WIDTH  (ACC_WIDTH)
    ) dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .acc_clear    (acc_clear),
        .valid_in     (valid_in),
        .act_in_flat  (act_in_flat),
        .wgt_in_flat  (wgt_in_flat),
        .acc_out_flat (acc_out_flat)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    // A = [[1,2],[3,4]], B = [[5,6],[7,8]] -> C = A*B = [[19,22],[43,50]]
    localparam signed [7:0] A00=1, A01=2, A10=3, A11=4;
    localparam signed [7:0] B00=5, B01=6, B10=7, B11=8;
    integer errors;

    task check(input [31:0] r, input [31:0] c, input signed [ACC_WIDTH-1:0] expected);
        reg signed [ACC_WIDTH-1:0] got;
        begin
            got = acc_out_flat[(r*ARRAY_COLS+c)*ACC_WIDTH +: ACC_WIDTH];
            if (got !== expected) begin
                $display("FAIL: C[%0d][%0d] = %0d, expected %0d", r, c, got, expected);
                errors = errors + 1;
            end else begin
                $display("PASS: C[%0d][%0d] = %0d", r, c, got);
            end
        end
    endtask

    task run_AB_pass;
        begin
            act_in_flat = {8'd0, A00};
            wgt_in_flat = {8'd0, B00};
            valid_in    = 1'b1;
            @(negedge clk);

            act_in_flat = {A10, A01};
            wgt_in_flat = {B01, B10};
            valid_in    = 1'b1;
            @(negedge clk);

            act_in_flat = {A11, 8'd0};
            wgt_in_flat = {B11, 8'd0};
            valid_in    = 1'b0;
            @(negedge clk);

            act_in_flat = 0;
            wgt_in_flat = 0;
            repeat (6) @(negedge clk);
        end
    endtask

    initial begin
        errors      = 0;
        rst_n       = 0;
        acc_clear   = 0;
        valid_in    = 0;
        act_in_flat = 0;
        wgt_in_flat = 0;

        @(negedge clk);
        rst_n = 1;

        @(negedge clk);
        acc_clear = 1;
        @(negedge clk);
        acc_clear = 1'b0;

        run_AB_pass;
        check(0, 0, 32'd19);
        check(0, 1, 32'd22);
        check(1, 0, 32'd43);
        check(1, 1, 32'd50);

        acc_clear = 1'b1;
        @(negedge clk);
        acc_clear = 1'b0;
        check(0, 0, 32'd0);
        check(0, 1, 32'd0);
        check(1, 0, 32'd0);
        check(1, 1, 32'd0);

        run_AB_pass;
        check(0, 0, 32'd19);
        check(0, 1, 32'd22);
        check(1, 0, 32'd43);
        check(1, 1, 32'd50);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
