`timescale 1ns/1ps

// Checks tile_feeder invalid input handling covering bad k_len, out of range write addresses, and K_MAX=1.
module tile_feeder_invalid_tb;

    localparam ARRAY_ROWS = 3;
    localparam ARRAY_COLS = 3;
    localparam ACT_WIDTH  = 8;
    localparam WGT_WIDTH  = 8;
    localparam ACC_WIDTH  = 32;
    localparam K_MAX      = 5;
    localparam K_BITS     = $clog2(K_MAX + 1);

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n, acc_clear;
    reg                        act_wr_en;
    reg [1:0]                  act_wr_row;
    reg [K_BITS-1:0]           act_wr_k;
    reg signed [ACT_WIDTH-1:0] act_wr_data;
    reg                        wgt_wr_en;
    reg [1:0]                  wgt_wr_col;
    reg [K_BITS-1:0]           wgt_wr_k;
    reg signed [WGT_WIDTH-1:0] wgt_wr_data;
    reg                        start;
    reg [K_BITS-1:0]           k_len;
    wire                       busy, done, error;
    wire                                               feed_valid;
    wire signed [ARRAY_ROWS*ACT_WIDTH-1:0]             feed_act;
    wire signed [ARRAY_COLS*WGT_WIDTH-1:0]             feed_wgt;
    wire signed [ARRAY_ROWS*ARRAY_COLS*ACC_WIDTH-1:0]  acc_out_flat;

    tile_feeder #(
        .ARRAY_ROWS (ARRAY_ROWS), .ARRAY_COLS (ARRAY_COLS),
        .ACT_WIDTH (ACT_WIDTH), .WGT_WIDTH (WGT_WIDTH), .K_MAX (K_MAX)
    ) feeder (
        .clk(clk), .rst_n(rst_n),
        .act_wr_en(act_wr_en), .act_wr_row(act_wr_row), .act_wr_k(act_wr_k), .act_wr_data(act_wr_data),
        .wgt_wr_en(wgt_wr_en), .wgt_wr_col(wgt_wr_col), .wgt_wr_k(wgt_wr_k), .wgt_wr_data(wgt_wr_data),
        .start(start), .k_len(k_len), .busy(busy), .done(done), .error(error),
        .valid_out(feed_valid), .act_out_flat(feed_act), .wgt_out_flat(feed_wgt)
    );

    pe_array #(
        .ARRAY_ROWS (ARRAY_ROWS), .ARRAY_COLS (ARRAY_COLS),
        .ACT_WIDTH (ACT_WIDTH), .WGT_WIDTH (WGT_WIDTH), .ACC_WIDTH (ACC_WIDTH)
    ) dut (
        .clk(clk), .rst_n(rst_n), .acc_clear(acc_clear), .valid_in(feed_valid),
        .act_in_flat(feed_act), .wgt_in_flat(feed_wgt), .acc_out_flat(acc_out_flat)
    );

    localparam K1_MAX  = 1;
    localparam K1_BITS = $clog2(K1_MAX + 1);
    reg rst_n_k1, acc_clear_k1;
    reg                     act_wr_en_k1;
    reg [0:0]               act_wr_row_k1;
    reg [K1_BITS-1:0]       act_wr_k_k1;
    reg signed [7:0]        act_wr_data_k1;
    reg                     wgt_wr_en_k1;
    reg [0:0]               wgt_wr_col_k1;
    reg [K1_BITS-1:0]       wgt_wr_k_k1;
    reg signed [7:0]        wgt_wr_data_k1;
    reg                     start_k1;
    reg [K1_BITS-1:0]       k_len_k1;
    wire                    busy_k1, done_k1, error_k1;
    wire                               feed_valid_k1;
    wire signed [2*8-1:0]              feed_act_k1;
    wire signed [2*8-1:0]              feed_wgt_k1;
    wire signed [2*2*32-1:0]           acc_k1;

    tile_feeder #(.ARRAY_ROWS(2), .ARRAY_COLS(2), .ACT_WIDTH(8), .WGT_WIDTH(8), .K_MAX(K1_MAX)) feeder_k1 (
        .clk(clk), .rst_n(rst_n_k1),
        .act_wr_en(act_wr_en_k1), .act_wr_row(act_wr_row_k1), .act_wr_k(act_wr_k_k1), .act_wr_data(act_wr_data_k1),
        .wgt_wr_en(wgt_wr_en_k1), .wgt_wr_col(wgt_wr_col_k1), .wgt_wr_k(wgt_wr_k_k1), .wgt_wr_data(wgt_wr_data_k1),
        .start(start_k1), .k_len(k_len_k1), .busy(busy_k1), .done(done_k1), .error(error_k1),
        .valid_out(feed_valid_k1), .act_out_flat(feed_act_k1), .wgt_out_flat(feed_wgt_k1));
    pe_array #(.ARRAY_ROWS(2), .ARRAY_COLS(2), .ACT_WIDTH(8), .WGT_WIDTH(8), .ACC_WIDTH(32)) dut_k1 (
        .clk(clk), .rst_n(rst_n_k1), .acc_clear(acc_clear_k1), .valid_in(feed_valid_k1),
        .act_in_flat(feed_act_k1), .wgt_in_flat(feed_wgt_k1), .acc_out_flat(acc_k1));

    task load_act_k1(input [0:0] row, input signed [7:0] d);
        begin act_wr_en_k1=1; act_wr_row_k1=row; act_wr_k_k1=0; act_wr_data_k1=d; @(negedge clk); act_wr_en_k1=0; end
    endtask
    task load_wgt_k1(input [0:0] col, input signed [7:0] d);
        begin wgt_wr_en_k1=1; wgt_wr_col_k1=col; wgt_wr_k_k1=0; wgt_wr_data_k1=d; @(negedge clk); wgt_wr_en_k1=0; end
    endtask

    integer errors;
    integer ii, jj;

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

    task load_act(input [1:0] row, input [K_BITS-1:0] k, input signed [ACT_WIDTH-1:0] d);
        begin act_wr_en=1; act_wr_row=row; act_wr_k=k; act_wr_data=d; @(negedge clk); act_wr_en=0; end
    endtask
    task load_wgt(input [1:0] col, input [K_BITS-1:0] k, input signed [WGT_WIDTH-1:0] d);
        begin wgt_wr_en=1; wgt_wr_col=col; wgt_wr_k=k; wgt_wr_data=d; @(negedge clk); wgt_wr_en=0; end
    endtask

    initial begin
        errors = 0;
        rst_n = 0; acc_clear = 0; start = 0; k_len = 0;
        act_wr_en = 0; wgt_wr_en = 0;
        @(negedge clk);
        rst_n = 1;

        k_len = 0;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;
        check_bit("k_len=0: busy stays 0", busy, 1'b0);
        check_bit("k_len=0: error pulses", error, 1'b1);
        @(negedge clk);
        check_bit("k_len=0: error is a one-cycle pulse", error, 1'b0);

        k_len = K_MAX + 1;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;
        check_bit("k_len>K_MAX: busy stays 0", busy, 1'b0);
        check_bit("k_len>K_MAX: error pulses", error, 1'b1);
        @(negedge clk);

        load_act(2'd3, 0, 8'sd99);
        check_bit("act row OOB: error pulses", error, 1'b1);
        load_act(0, K_MAX, 8'sd99);
        check_bit("act k OOB: error pulses", error, 1'b1);
        load_wgt(2'd3, 0, 8'sd99);
        check_bit("wgt col OOB: error pulses", error, 1'b1);
        load_wgt(0, K_MAX, 8'sd99);
        check_bit("wgt k OOB: error pulses", error, 1'b1);

        load_act(0, 0, 8'sd1);
        check_bit("legitimate write: error stays 0", error, 1'b0);

        for (ii = 0; ii < ARRAY_ROWS; ii = ii + 1)
            for (jj = 0; jj < K_MAX; jj = jj + 1)
                load_act(ii, jj, 8'sd1);
        for (ii = 0; ii < ARRAY_COLS; ii = ii + 1)
            for (jj = 0; jj < K_MAX; jj = jj + 1)
                load_wgt(ii, jj, 8'sd1);

        acc_clear = 1'b1;
        @(negedge clk);
        acc_clear = 1'b0;

        @(negedge clk);
        k_len = K_MAX;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;
        check_bit("k_len=K_MAX: accepted (busy)", busy, 1'b1);

        wait (done);
        @(negedge clk);

        for (ii = 0; ii < ARRAY_ROWS; ii = ii + 1)
            for (jj = 0; jj < ARRAY_COLS; jj = jj + 1) begin
                if (acc_out_flat[(ii*ARRAY_COLS+jj)*ACC_WIDTH +: ACC_WIDTH] !== K_MAX) begin
                    $display("FAIL: C[%0d][%0d] = %0d, expected %0d (uncorrupted)",
                              ii, jj, acc_out_flat[(ii*ARRAY_COLS+jj)*ACC_WIDTH +: ACC_WIDTH], K_MAX);
                    errors = errors + 1;
                end else begin
                    $display("PASS: C[%0d][%0d] = %0d (uncorrupted by rejected OOB writes)",
                              ii, jj, acc_out_flat[(ii*ARRAY_COLS+jj)*ACC_WIDTH +: ACC_WIDTH]);
                end
            end

        rst_n_k1 = 0; acc_clear_k1 = 0; start_k1 = 0; k_len_k1 = 0;
        act_wr_en_k1 = 0; wgt_wr_en_k1 = 0;
        @(negedge clk);
        rst_n_k1 = 1;

        k_len_k1 = 0;
        start_k1 = 1'b1;
        @(negedge clk);
        start_k1 = 1'b0;
        check_bit("K_MAX=1, k_len=0: busy stays 0", busy_k1, 1'b0);
        check_bit("K_MAX=1, k_len=0: error pulses", error_k1, 1'b1);
        @(negedge clk);

        acc_clear_k1 = 1'b1;
        @(negedge clk);
        acc_clear_k1 = 1'b0;
        load_act_k1(0, 8'sd2);
        load_act_k1(1, 8'sd3);
        load_wgt_k1(0, 8'sd5);
        load_wgt_k1(1, 8'sd7);

        @(negedge clk);
        k_len_k1 = 1;
        start_k1 = 1'b1;
        @(negedge clk);
        start_k1 = 1'b0;
        check_bit("K_MAX=1, k_len=1: accepted (busy)", busy_k1, 1'b1);

        wait (done_k1);
        @(negedge clk);
        if (acc_k1[0*32 +: 32] !== 32'sd10 || acc_k1[1*32 +: 32] !== 32'sd14 ||
            acc_k1[2*32 +: 32] !== 32'sd15 || acc_k1[3*32 +: 32] !== 32'sd21) begin
            $display("FAIL: K_MAX=1 result = %0d,%0d,%0d,%0d expected 10,14,15,21",
                      acc_k1[0*32 +: 32], acc_k1[1*32 +: 32], acc_k1[2*32 +: 32], acc_k1[3*32 +: 32]);
            errors = errors + 1;
        end else begin
            $display("PASS: K_MAX=1 result = 10,14,15,21");
        end

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
