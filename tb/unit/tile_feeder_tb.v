`timescale 1ns/1ps

// End to end check where tile_feeder streams a 2x2 tile into pe_array with hardware generated skew.
module tile_feeder_tb;

    localparam ARRAY_ROWS = 2;
    localparam ARRAY_COLS = 2;
    localparam ACT_WIDTH  = 8;
    localparam WGT_WIDTH  = 8;
    localparam ACC_WIDTH  = 32;
    localparam K_MAX      = 4;
    localparam K_BITS     = $clog2(K_MAX + 1);

    reg clk;
    reg rst_n;
    reg acc_clear;

    reg                         act_wr_en;
    reg [0:0]                   act_wr_row;
    reg [K_BITS-1:0]            act_wr_k;
    reg signed [ACT_WIDTH-1:0]  act_wr_data;

    reg                         wgt_wr_en;
    reg [0:0]                   wgt_wr_col;
    reg [K_BITS-1:0]            wgt_wr_k;
    reg signed [WGT_WIDTH-1:0]  wgt_wr_data;

    reg                  start;
    reg [K_BITS-1:0]     k_len;
    wire                 busy, done;

    wire                                              feed_valid;
    wire signed [ARRAY_ROWS*ACT_WIDTH-1:0]            feed_act;
    wire signed [ARRAY_COLS*WGT_WIDTH-1:0]             feed_wgt;
    wire signed [ARRAY_ROWS*ARRAY_COLS*ACC_WIDTH-1:0]  acc_out_flat;

    tile_feeder #(
        .ARRAY_ROWS (ARRAY_ROWS),
        .ARRAY_COLS (ARRAY_COLS),
        .ACT_WIDTH  (ACT_WIDTH),
        .WGT_WIDTH  (WGT_WIDTH),
        .K_MAX      (K_MAX)
    ) feeder (
        .clk          (clk),
        .rst_n        (rst_n),
        .act_wr_en    (act_wr_en),
        .act_wr_row   (act_wr_row),
        .act_wr_k     (act_wr_k),
        .act_wr_data  (act_wr_data),
        .wgt_wr_en    (wgt_wr_en),
        .wgt_wr_col   (wgt_wr_col),
        .wgt_wr_k     (wgt_wr_k),
        .wgt_wr_data  (wgt_wr_data),
        .start        (start),
        .k_len        (k_len),
        .busy         (busy),
        .done         (done),
        .valid_out    (feed_valid),
        .act_out_flat (feed_act),
        .wgt_out_flat (feed_wgt)
    );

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
        .valid_in     (feed_valid),
        .act_in_flat  (feed_act),
        .wgt_in_flat  (feed_wgt),
        .acc_out_flat (acc_out_flat)
    );

    initial clk = 0;
    always #5 clk = ~clk;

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

    task load_act(input [0:0] row, input [K_BITS-1:0] k, input signed [ACT_WIDTH-1:0] data);
        begin
            @(negedge clk);
            act_wr_en   = 1'b1;
            act_wr_row  = row;
            act_wr_k    = k;
            act_wr_data = data;
            @(negedge clk);
            act_wr_en = 1'b0;
        end
    endtask

    task load_wgt(input [0:0] col, input [K_BITS-1:0] k, input signed [WGT_WIDTH-1:0] data);
        begin
            @(negedge clk);
            wgt_wr_en   = 1'b1;
            wgt_wr_col  = col;
            wgt_wr_k    = k;
            wgt_wr_data = data;
            @(negedge clk);
            wgt_wr_en = 1'b0;
        end
    endtask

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

    localparam SKEW_MAX = ARRAY_ROWS + ARRAY_COLS - 2;

    initial begin
        errors      = 0;
        rst_n       = 0;
        acc_clear   = 0;
        start       = 0;
        k_len       = 0;
        act_wr_en   = 0;
        wgt_wr_en   = 0;

        @(negedge clk);
        rst_n = 1;

        @(negedge clk);
        acc_clear = 1;

        @(negedge clk);
        acc_clear = 1'b0;

        load_act(0, 0, A00); load_act(0, 1, A01);
        load_act(1, 0, A10); load_act(1, 1, A11);
        load_wgt(0, 0, B00); load_wgt(0, 1, B10);
        load_wgt(1, 0, B01); load_wgt(1, 1, B11);

        @(negedge clk);
        k_len = 2;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        check_bit("D: busy right after start", busy, 1'b1);
        check_int("D: cnt right after start", feeder.cnt, 32'd0);

        start = 1'b1;
        k_len = 4;
        @(negedge clk);
        start = 1'b0;
        k_len = 2;
        check_int("E: k_len_r unaffected by start-while-busy", feeder.k_len_r, 32'd2);
        check_int("E: stream_len unaffected by start-while-busy", feeder.stream_len, SKEW_MAX + 2);

        repeat (SKEW_MAX + 2 - 2) @(negedge clk);
        check_bit("D: busy at last data cycle", busy, 1'b1);
        check_bit("D: done not yet asserted", done, 1'b0);
        check_int("D: cnt at last data cycle", feeder.cnt, SKEW_MAX + 2 - 1);

        @(negedge clk);
        check_bit("D: done asserted exactly one cycle later", done, 1'b1);
        check_bit("D: busy dropped with done", busy, 1'b0);

        @(negedge clk);
        check_bit("D: done is a one-cycle pulse", done, 1'b0);

        check(0, 0, 32'd19);
        check(0, 1, 32'd22);
        check(1, 0, 32'd43);
        check(1, 1, 32'd50);


        acc_clear = 1'b1;
        @(negedge clk);
        acc_clear = 1'b0;
        load_act(0, 0, 8'sd2); load_act(0, 1, 8'sd0);
        load_act(1, 0, 8'sd0); load_act(1, 1, 8'sd2);
        load_wgt(0, 0, 8'sd3); load_wgt(0, 1, 8'sd0);
        load_wgt(1, 0, 8'sd0); load_wgt(1, 1, 8'sd3);

        @(negedge clk);
        k_len = 2;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        act_wr_en   = 1'b1;
        act_wr_row  = 0;
        act_wr_k    = 0;
        act_wr_data = 8'sd99;
        wgt_wr_en   = 1'b1;
        wgt_wr_col  = 0;
        wgt_wr_k    = 0;
        wgt_wr_data = 8'sd99;
        check_bit("H: array is busy during the attempted conflicting write", busy, 1'b1);
        @(negedge clk);
        act_wr_en = 1'b0;
        wgt_wr_en = 1'b0;

        wait (done);
        @(negedge clk);
        check(0, 0, 32'd6);
        check(0, 1, 32'd0);
        check(1, 0, 32'd0);
        check(1, 1, 32'd6);

        acc_clear = 1'b1;
        @(negedge clk);
        acc_clear = 1'b0;
        load_act(0, 0, A00); load_act(0, 1, A01);
        load_act(1, 0, A10); load_act(1, 1, A11);
        load_wgt(0, 0, B00); load_wgt(0, 1, B10);
        load_wgt(1, 0, B01); load_wgt(1, 1, B11);

        @(negedge clk);
        k_len = 2;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        wait (done);
        @(negedge clk);
        check(0, 0, 32'd19);
        check(0, 1, 32'd22);
        check(1, 0, 32'd43);
        check(1, 1, 32'd50);

        acc_clear = 1'b1;
        @(negedge clk);
        acc_clear = 1'b0;
        load_act(0, 0, 8'sd3);
        load_act(1, 0, 8'sd5);
        load_wgt(0, 0, 8'sd2);
        load_wgt(1, 0, 8'sd4);

        @(negedge clk);
        k_len = 1;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        wait (done);
        @(negedge clk);
        check(0, 0, 32'd6);
        check(0, 1, 32'd12);
        check(1, 0, 32'd10);
        check(1, 1, 32'd20);

        acc_clear = 1'b1;
        @(negedge clk);
        acc_clear = 1'b0;
        load_act(0, 0, 8'sd1); load_act(0, 1, 8'sd2); load_act(0, 2, 8'sd3); load_act(0, 3, 8'sd4);
        load_act(1, 0, 8'sd5); load_act(1, 1, 8'sd6); load_act(1, 2, 8'sd7); load_act(1, 3, 8'sd8);
        load_wgt(0, 0, 8'sd1); load_wgt(0, 1, 8'sd1); load_wgt(0, 2, 8'sd1); load_wgt(0, 3, 8'sd1);
        load_wgt(1, 0, 8'sd2); load_wgt(1, 1, 8'sd2); load_wgt(1, 2, 8'sd2); load_wgt(1, 3, 8'sd2);

        @(negedge clk);
        k_len = 4;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        wait (done);
        @(negedge clk);
        check(0, 0, 32'd10);
        check(0, 1, 32'd20);
        check(1, 0, 32'd26);
        check(1, 1, 32'd52);

        acc_clear = 1'b1;
        @(negedge clk);
        acc_clear = 1'b0;
        load_act(0, 0, 8'sd1); load_act(0, 1, 8'sd1); load_act(0, 2, 8'sd1); load_act(0, 3, 8'sd1);
        load_act(1, 0, 8'sd1); load_act(1, 1, 8'sd1); load_act(1, 2, 8'sd1); load_act(1, 3, 8'sd1);
        load_wgt(0, 0, 8'sd1); load_wgt(0, 1, 8'sd1); load_wgt(0, 2, 8'sd1); load_wgt(0, 3, 8'sd1);
        load_wgt(1, 0, 8'sd1); load_wgt(1, 1, 8'sd1); load_wgt(1, 2, 8'sd1); load_wgt(1, 3, 8'sd1);

        @(negedge clk);
        k_len = 4;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        repeat (2) @(negedge clk);
        check_bit("G: busy before reset", busy, 1'b1);
        rst_n = 1'b0;
        @(negedge clk);
        check_bit("G: busy cleared by reset", busy, 1'b0);
        check_bit("G: done cleared by reset", done, 1'b0);
        check_int("G: cnt cleared by reset", feeder.cnt, 32'd0);
        rst_n = 1'b1;
        @(negedge clk);

        acc_clear = 1'b1;
        @(negedge clk);
        acc_clear = 1'b0;
        load_act(0, 0, A00); load_act(0, 1, A01);
        load_act(1, 0, A10); load_act(1, 1, A11);
        load_wgt(0, 0, B00); load_wgt(0, 1, B10);
        load_wgt(1, 0, B01); load_wgt(1, 1, B11);

        @(negedge clk);
        k_len = 2;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        wait (done);
        @(negedge clk);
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
