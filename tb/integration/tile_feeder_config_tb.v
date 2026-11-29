`timescale 1ns/1ps

// Sweeps tile_feeder and pe_array across 1x1, 1xN, Nx1, and larger square array shapes.
module tile_feeder_config_tb;

    integer errors;
    integer r, c, k;

    task check(input [511:0] label, input signed [31:0] got, input signed [31:0] expected);
        begin
            if (got !== expected) begin
                $display("FAIL: %0s = %0d, expected %0d", label, got, expected);
                errors = errors + 1;
            end else begin
                $display("PASS: %0s = %0d", label, got);
            end
        end
    endtask

    reg clk = 0;
    always #5 clk = ~clk;

    localparam R0 = 1, C0 = 1, K0 = 2;
    localparam KB0 = $clog2(K0 + 1);
    reg rst_n0, acc_clear0;
    reg act_wr_en0; reg [0:0] act_wr_row0; reg [KB0-1:0] act_wr_k0; reg signed [7:0] act_wr_data0;
    reg wgt_wr_en0; reg [0:0] wgt_wr_col0; reg [KB0-1:0] wgt_wr_k0; reg signed [7:0] wgt_wr_data0;
    reg start0; reg [KB0-1:0] k_len0; wire busy0, done0;
    wire feed_valid0;
    wire signed [R0*8-1:0] feed_act0;
    wire signed [C0*8-1:0] feed_wgt0;
    wire signed [R0*C0*32-1:0] acc0;

    tile_feeder #(.ARRAY_ROWS(R0), .ARRAY_COLS(C0), .ACT_WIDTH(8), .WGT_WIDTH(8), .K_MAX(K0)) feeder0 (
        .clk(clk), .rst_n(rst_n0), .act_wr_en(act_wr_en0), .act_wr_row(act_wr_row0), .act_wr_k(act_wr_k0), .act_wr_data(act_wr_data0),
        .wgt_wr_en(wgt_wr_en0), .wgt_wr_col(wgt_wr_col0), .wgt_wr_k(wgt_wr_k0), .wgt_wr_data(wgt_wr_data0),
        .start(start0), .k_len(k_len0), .busy(busy0), .done(done0), .valid_out(feed_valid0), .act_out_flat(feed_act0), .wgt_out_flat(feed_wgt0));
    pe_array #(.ARRAY_ROWS(R0), .ARRAY_COLS(C0), .ACT_WIDTH(8), .WGT_WIDTH(8), .ACC_WIDTH(32)) dut0 (
        .clk(clk), .rst_n(rst_n0), .acc_clear(acc_clear0), .valid_in(feed_valid0),
        .act_in_flat(feed_act0), .wgt_in_flat(feed_wgt0), .acc_out_flat(acc0));

    task load_act0(input [0:0] row, input [KB0-1:0] kk, input signed [7:0] d);
        begin @(negedge clk); act_wr_en0=1; act_wr_row0=row; act_wr_k0=kk; act_wr_data0=d; @(negedge clk); act_wr_en0=0; end
    endtask
    task load_wgt0(input [0:0] col, input [KB0-1:0] kk, input signed [7:0] d);
        begin @(negedge clk); wgt_wr_en0=1; wgt_wr_col0=col; wgt_wr_k0=kk; wgt_wr_data0=d; @(negedge clk); wgt_wr_en0=0; end
    endtask

    localparam R1 = 1, C1 = 3, K1 = 4;
    localparam KB1 = $clog2(K1 + 1);
    reg rst_n1, acc_clear1;
    reg act_wr_en1; reg [0:0] act_wr_row1; reg [KB1-1:0] act_wr_k1; reg signed [7:0] act_wr_data1;
    reg wgt_wr_en1; reg [1:0] wgt_wr_col1; reg [KB1-1:0] wgt_wr_k1; reg signed [7:0] wgt_wr_data1;
    reg start1; reg [KB1-1:0] k_len1; wire busy1, done1;
    wire feed_valid1;
    wire signed [R1*8-1:0] feed_act1;
    wire signed [C1*8-1:0] feed_wgt1;
    wire signed [R1*C1*32-1:0] acc1;

    tile_feeder #(.ARRAY_ROWS(R1), .ARRAY_COLS(C1), .ACT_WIDTH(8), .WGT_WIDTH(8), .K_MAX(K1)) feeder1 (
        .clk(clk), .rst_n(rst_n1), .act_wr_en(act_wr_en1), .act_wr_row(act_wr_row1), .act_wr_k(act_wr_k1), .act_wr_data(act_wr_data1),
        .wgt_wr_en(wgt_wr_en1), .wgt_wr_col(wgt_wr_col1), .wgt_wr_k(wgt_wr_k1), .wgt_wr_data(wgt_wr_data1),
        .start(start1), .k_len(k_len1), .busy(busy1), .done(done1), .valid_out(feed_valid1), .act_out_flat(feed_act1), .wgt_out_flat(feed_wgt1));
    pe_array #(.ARRAY_ROWS(R1), .ARRAY_COLS(C1), .ACT_WIDTH(8), .WGT_WIDTH(8), .ACC_WIDTH(32)) dut1 (
        .clk(clk), .rst_n(rst_n1), .acc_clear(acc_clear1), .valid_in(feed_valid1),
        .act_in_flat(feed_act1), .wgt_in_flat(feed_wgt1), .acc_out_flat(acc1));

    task load_act1(input [0:0] row, input [KB1-1:0] kk, input signed [7:0] d);
        begin @(negedge clk); act_wr_en1=1; act_wr_row1=row; act_wr_k1=kk; act_wr_data1=d; @(negedge clk); act_wr_en1=0; end
    endtask
    task load_wgt1(input [1:0] col, input [KB1-1:0] kk, input signed [7:0] d);
        begin @(negedge clk); wgt_wr_en1=1; wgt_wr_col1=col; wgt_wr_k1=kk; wgt_wr_data1=d; @(negedge clk); wgt_wr_en1=0; end
    endtask

    localparam R2 = 3, C2 = 1, K2 = 4;
    localparam KB2 = $clog2(K2 + 1);
    reg rst_n2, acc_clear2;
    reg act_wr_en2; reg [1:0] act_wr_row2; reg [KB2-1:0] act_wr_k2; reg signed [7:0] act_wr_data2;
    reg wgt_wr_en2; reg [0:0] wgt_wr_col2; reg [KB2-1:0] wgt_wr_k2; reg signed [7:0] wgt_wr_data2;
    reg start2; reg [KB2-1:0] k_len2; wire busy2, done2;
    wire feed_valid2;
    wire signed [R2*8-1:0] feed_act2;
    wire signed [C2*8-1:0] feed_wgt2;
    wire signed [R2*C2*32-1:0] acc2;

    tile_feeder #(.ARRAY_ROWS(R2), .ARRAY_COLS(C2), .ACT_WIDTH(8), .WGT_WIDTH(8), .K_MAX(K2)) feeder2 (
        .clk(clk), .rst_n(rst_n2), .act_wr_en(act_wr_en2), .act_wr_row(act_wr_row2), .act_wr_k(act_wr_k2), .act_wr_data(act_wr_data2),
        .wgt_wr_en(wgt_wr_en2), .wgt_wr_col(wgt_wr_col2), .wgt_wr_k(wgt_wr_k2), .wgt_wr_data(wgt_wr_data2),
        .start(start2), .k_len(k_len2), .busy(busy2), .done(done2), .valid_out(feed_valid2), .act_out_flat(feed_act2), .wgt_out_flat(feed_wgt2));
    pe_array #(.ARRAY_ROWS(R2), .ARRAY_COLS(C2), .ACT_WIDTH(8), .WGT_WIDTH(8), .ACC_WIDTH(32)) dut2 (
        .clk(clk), .rst_n(rst_n2), .acc_clear(acc_clear2), .valid_in(feed_valid2),
        .act_in_flat(feed_act2), .wgt_in_flat(feed_wgt2), .acc_out_flat(acc2));

    task load_act2(input [1:0] row, input [KB2-1:0] kk, input signed [7:0] d);
        begin @(negedge clk); act_wr_en2=1; act_wr_row2=row; act_wr_k2=kk; act_wr_data2=d; @(negedge clk); act_wr_en2=0; end
    endtask
    task load_wgt2(input [0:0] col, input [KB2-1:0] kk, input signed [7:0] d);
        begin @(negedge clk); wgt_wr_en2=1; wgt_wr_col2=col; wgt_wr_k2=kk; wgt_wr_data2=d; @(negedge clk); wgt_wr_en2=0; end
    endtask

    localparam R3 = 3, C3 = 3, K3 = 4;
    localparam KB3 = $clog2(K3 + 1);
    reg rst_n3, acc_clear3;
    reg act_wr_en3; reg [1:0] act_wr_row3; reg [KB3-1:0] act_wr_k3; reg signed [7:0] act_wr_data3;
    reg wgt_wr_en3; reg [1:0] wgt_wr_col3; reg [KB3-1:0] wgt_wr_k3; reg signed [7:0] wgt_wr_data3;
    reg start3; reg [KB3-1:0] k_len3; wire busy3, done3;
    wire feed_valid3;
    wire signed [R3*8-1:0] feed_act3;
    wire signed [C3*8-1:0] feed_wgt3;
    wire signed [R3*C3*32-1:0] acc3;

    tile_feeder #(.ARRAY_ROWS(R3), .ARRAY_COLS(C3), .ACT_WIDTH(8), .WGT_WIDTH(8), .K_MAX(K3)) feeder3 (
        .clk(clk), .rst_n(rst_n3), .act_wr_en(act_wr_en3), .act_wr_row(act_wr_row3), .act_wr_k(act_wr_k3), .act_wr_data(act_wr_data3),
        .wgt_wr_en(wgt_wr_en3), .wgt_wr_col(wgt_wr_col3), .wgt_wr_k(wgt_wr_k3), .wgt_wr_data(wgt_wr_data3),
        .start(start3), .k_len(k_len3), .busy(busy3), .done(done3), .valid_out(feed_valid3), .act_out_flat(feed_act3), .wgt_out_flat(feed_wgt3));
    pe_array #(.ARRAY_ROWS(R3), .ARRAY_COLS(C3), .ACT_WIDTH(8), .WGT_WIDTH(8), .ACC_WIDTH(32)) dut3 (
        .clk(clk), .rst_n(rst_n3), .acc_clear(acc_clear3), .valid_in(feed_valid3),
        .act_in_flat(feed_act3), .wgt_in_flat(feed_wgt3), .acc_out_flat(acc3));

    task load_act3(input [1:0] row, input [KB3-1:0] kk, input signed [7:0] d);
        begin @(negedge clk); act_wr_en3=1; act_wr_row3=row; act_wr_k3=kk; act_wr_data3=d; @(negedge clk); act_wr_en3=0; end
    endtask
    task load_wgt3(input [1:0] col, input [KB3-1:0] kk, input signed [7:0] d);
        begin @(negedge clk); wgt_wr_en3=1; wgt_wr_col3=col; wgt_wr_k3=kk; wgt_wr_data3=d; @(negedge clk); wgt_wr_en3=0; end
    endtask

    reg signed [7:0] A1 [0:0][0:1];
    reg signed [7:0] B1 [0:1][0:2];
    reg signed [7:0] A2 [0:2][0:1];
    reg signed [7:0] B2 [0:1][0:0];
    reg signed [7:0] A3 [0:2][0:2];
    reg signed [7:0] B3 [0:2][0:2];

    initial begin
        errors = 0;

        rst_n0 = 0; acc_clear0 = 0; start0 = 0; k_len0 = 0; act_wr_en0 = 0; wgt_wr_en0 = 0;
        @(negedge clk); rst_n0 = 1;
        @(negedge clk); acc_clear0 = 1;
        @(negedge clk); acc_clear0 = 0;
        load_act0(0, 0, 8'sd6);
        load_act0(0, 1, 8'sd1);
        load_wgt0(0, 0, 8'sd7);
        load_wgt0(0, 1, 8'sd1);
        @(negedge clk);
        k_len0 = 2; start0 = 1;
        @(negedge clk);
        start0 = 0;
        wait (done0);
        @(negedge clk);
        check("1x1 C[0][0]", acc0[0 +: 32], 32'sd43);

        A1[0][0] = 1; A1[0][1] = 2;
        B1[0][0] = 1; B1[0][1] = 0; B1[0][2] = 1;
        B1[1][0] = 0; B1[1][1] = 1; B1[1][2] = 1;

        rst_n1 = 0; acc_clear1 = 0; start1 = 0; k_len1 = 0; act_wr_en1 = 0; wgt_wr_en1 = 0;
        @(negedge clk); rst_n1 = 1;
        @(negedge clk); acc_clear1 = 1;
        @(negedge clk); acc_clear1 = 0;

        for (k = 0; k < 2; k = k + 1) load_act1(0, k, A1[0][k]);
        for (c = 0; c < 3; c = c + 1)
            for (k = 0; k < 2; k = k + 1)
                load_wgt1(c, k, B1[k][c]);

        @(negedge clk);
        k_len1 = 2; start1 = 1;
        @(negedge clk);
        start1 = 0;
        wait (done1);
        @(negedge clk);
        check("1x3 C[0][0]", acc1[0*32 +: 32], 32'sd1);
        check("1x3 C[0][1]", acc1[1*32 +: 32], 32'sd2);
        check("1x3 C[0][2]", acc1[2*32 +: 32], 32'sd3);

        A2[0][0] = 1; A2[0][1] = 2;
        A2[1][0] = 3; A2[1][1] = 4;
        A2[2][0] = 5; A2[2][1] = 6;
        B2[0][0] = 1; B2[1][0] = 1;

        rst_n2 = 0; acc_clear2 = 0; start2 = 0; k_len2 = 0; act_wr_en2 = 0; wgt_wr_en2 = 0;
        @(negedge clk); rst_n2 = 1;
        @(negedge clk); acc_clear2 = 1;
        @(negedge clk); acc_clear2 = 0;

        for (r = 0; r < 3; r = r + 1)
            for (k = 0; k < 2; k = k + 1)
                load_act2(r, k, A2[r][k]);
        for (k = 0; k < 2; k = k + 1) load_wgt2(0, k, B2[k][0]);

        @(negedge clk);
        k_len2 = 2; start2 = 1;
        @(negedge clk);
        start2 = 0;
        wait (done2);
        @(negedge clk);
        check("3x1 C[0][0]", acc2[0*32 +: 32], 32'sd3);
        check("3x1 C[1][0]", acc2[1*32 +: 32], 32'sd7);
        check("3x1 C[2][0]", acc2[2*32 +: 32], 32'sd11);

        A3[0][0]=1; A3[0][1]=0; A3[0][2]=0;
        A3[1][0]=0; A3[1][1]=1; A3[1][2]=0;
        A3[2][0]=0; A3[2][1]=0; A3[2][2]=1;
        B3[0][0]=1; B3[0][1]=2; B3[0][2]=3;
        B3[1][0]=4; B3[1][1]=5; B3[1][2]=6;
        B3[2][0]=7; B3[2][1]=8; B3[2][2]=9;

        rst_n3 = 0; acc_clear3 = 0; start3 = 0; k_len3 = 0; act_wr_en3 = 0; wgt_wr_en3 = 0;
        @(negedge clk); rst_n3 = 1;
        @(negedge clk); acc_clear3 = 1;
        @(negedge clk); acc_clear3 = 0;

        for (r = 0; r < 3; r = r + 1)
            for (k = 0; k < 3; k = k + 1)
                load_act3(r, k, A3[r][k]);
        for (c = 0; c < 3; c = c + 1)
            for (k = 0; k < 3; k = k + 1)
                load_wgt3(c, k, B3[k][c]);

        @(negedge clk);
        k_len3 = 3; start3 = 1;
        @(negedge clk);
        start3 = 0;
        wait (done3);
        @(negedge clk);
        for (r = 0; r < 3; r = r + 1)
            for (c = 0; c < 3; c = c + 1)
                check("3x3 C element", acc3[(r*3+c)*32 +: 32], B3[r][c]);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
