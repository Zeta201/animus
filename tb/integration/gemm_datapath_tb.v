`timescale 1ns/1ps

// Integrated tile_feeder and pe_array checks at 4x4, including K split across multiple chunks, verified against an independent reference.
module gemm_datapath_tb;

    localparam ARRAY_ROWS = 4;
    localparam ARRAY_COLS = 4;
    localparam ACT_WIDTH  = 8;
    localparam WGT_WIDTH  = 8;
    localparam ACC_WIDTH  = 32;
    localparam K_MAX      = 8;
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

    reg signed [7:0]  A [0:3][0:8];
    reg signed [7:0]  B [0:8][0:3];
    reg signed [31:0] C_ref [0:3][0:3];

    integer ii, jj, kk;
    integer errors;

    task compute_ref(input integer m, input integer n, input integer k);
        reg signed [63:0] sum;
        begin
            for (ii = 0; ii < m; ii = ii + 1)
                for (jj = 0; jj < n; jj = jj + 1) begin
                    sum = 0;
                    for (kk = 0; kk < k; kk = kk + 1)
                        sum = sum + A[ii][kk] * B[kk][jj];
                    C_ref[ii][jj] = sum;
                end
        end
    endtask

    task check_all(input [511:0] label, input integer m, input integer n);
        reg signed [ACC_WIDTH-1:0] got;
        begin
            for (ii = 0; ii < m; ii = ii + 1)
                for (jj = 0; jj < n; jj = jj + 1) begin
                    got = acc_out_flat[(ii*ARRAY_COLS+jj)*ACC_WIDTH +: ACC_WIDTH];
                    if (got !== C_ref[ii][jj]) begin
                        $display("FAIL %0s: C[%0d][%0d] = %0d, expected %0d", label, ii, jj, got, C_ref[ii][jj]);
                        errors = errors + 1;
                    end else begin
                        $display("PASS %0s: C[%0d][%0d] = %0d", label, ii, jj, got);
                    end
                end
        end
    endtask

    task load_act(input [1:0] row, input [K_BITS-1:0] k, input signed [ACT_WIDTH-1:0] d);
        begin act_wr_en=1; act_wr_row=row; act_wr_k=k; act_wr_data=d; @(negedge clk); act_wr_en=0; end
    endtask
    task load_wgt(input [1:0] col, input [K_BITS-1:0] k, input signed [WGT_WIDTH-1:0] d);
        begin wgt_wr_en=1; wgt_wr_col=col; wgt_wr_k=k; wgt_wr_data=d; @(negedge clk); wgt_wr_en=0; end
    endtask

    task load_tile(input integer k);
        begin
            for (ii = 0; ii < ARRAY_ROWS; ii = ii + 1)
                for (kk = 0; kk < k; kk = kk + 1)
                    load_act(ii, kk, A[ii][kk]);
            for (jj = 0; jj < ARRAY_COLS; jj = jj + 1)
                for (kk = 0; kk < k; kk = kk + 1)
                    load_wgt(jj, kk, B[kk][jj]);
        end
    endtask

    task run_stream(input [K_BITS-1:0] k);
        begin
            @(negedge clk);
            k_len = k;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;
            wait (done);
            @(negedge clk);
        end
    endtask

    task clear_accumulators;
        begin
            acc_clear = 1'b1;
            @(negedge clk);
            acc_clear = 1'b0;
        end
    endtask

    initial begin
        errors = 0;
        rst_n = 0; acc_clear = 0; start = 0; k_len = 0;
        act_wr_en = 0; wgt_wr_en = 0;
        @(negedge clk);
        rst_n = 1;

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                A[ii][kk] = ii + kk + 1;
        for (kk = 0; kk < 4; kk = kk + 1)
            for (jj = 0; jj < 4; jj = jj + 1)
                B[kk][jj] = kk + jj + 1;
        compute_ref(4, 4, 4);

        clear_accumulators;
        load_tile(4);
        run_stream(4);
        check_all("4x4 positive-only", 4, 4);

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                A[ii][kk] = -(ii + kk + 1);
        for (kk = 0; kk < 4; kk = kk + 1)
            for (jj = 0; jj < 4; jj = jj + 1)
                B[kk][jj] = -(kk + jj + 1);
        compute_ref(4, 4, 4);

        clear_accumulators;
        load_tile(4);
        run_stream(4);
        check_all("4x4 negative-only", 4, 4);

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                A[ii][kk] = ((ii + kk) % 2 == 0) ? (ii + kk + 1) : -(ii + kk + 1);
        for (kk = 0; kk < 4; kk = kk + 1)
            for (jj = 0; jj < 4; jj = jj + 1)
                B[kk][jj] = ((kk + jj) % 2 == 0) ? -(kk + jj + 1) : (kk + jj + 1);
        compute_ref(4, 4, 4);

        clear_accumulators;
        load_tile(4);
        run_stream(4);
        check_all("4x4 mixed-sign", 4, 4);

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                A[ii][kk] = $random;
        for (kk = 0; kk < 4; kk = kk + 1)
            for (jj = 0; jj < 4; jj = jj + 1)
                B[kk][jj] = $random;
        compute_ref(4, 4, 4);

        clear_accumulators;
        load_tile(4);
        run_stream(4);
        check_all("4x4 randomized", 4, 4);

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 8; kk = kk + 1)
                A[ii][kk] = ((ii + kk) % 3) - 1;
        for (kk = 0; kk < 8; kk = kk + 1)
            for (jj = 0; jj < 4; jj = jj + 1)
                B[kk][jj] = ((kk + jj) % 3) - 1;
        compute_ref(4, 4, 8);

        clear_accumulators;

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                load_act(ii, kk, A[ii][kk]);
        for (jj = 0; jj < 4; jj = jj + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                load_wgt(jj, kk, B[kk][jj]);
        run_stream(4);

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                load_act(ii, kk, A[ii][kk + 4]);
        for (jj = 0; jj < 4; jj = jj + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                load_wgt(jj, kk, B[kk + 4][jj]);
        run_stream(4);

        check_all("4x4 K-split-2-chunks", 4, 4);

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 9; kk = kk + 1)
                A[ii][kk] = ((ii + 2*kk) % 5) - 2;
        for (kk = 0; kk < 9; kk = kk + 1)
            for (jj = 0; jj < 4; jj = jj + 1)
                B[kk][jj] = ((2*kk + jj) % 5) - 2;
        compute_ref(4, 4, 9);

        clear_accumulators;

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 3; kk = kk + 1)
                load_act(ii, kk, A[ii][kk]);
        for (jj = 0; jj < 4; jj = jj + 1)
            for (kk = 0; kk < 3; kk = kk + 1)
                load_wgt(jj, kk, B[kk][jj]);
        run_stream(3);

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 3; kk = kk + 1)
                load_act(ii, kk, A[ii][kk + 3]);
        for (jj = 0; jj < 4; jj = jj + 1)
            for (kk = 0; kk < 3; kk = kk + 1)
                load_wgt(jj, kk, B[kk + 3][jj]);
        run_stream(3);

        compute_ref(4, 4, 6);
        check_all("4x4 K-split-3-chunks (partial after chunk 2/3)", 4, 4);

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 3; kk = kk + 1)
                load_act(ii, kk, A[ii][kk + 6]);
        for (jj = 0; jj < 4; jj = jj + 1)
            for (kk = 0; kk < 3; kk = kk + 1)
                load_wgt(jj, kk, B[kk + 6][jj]);
        run_stream(3);

        compute_ref(4, 4, 9);
        check_all("4x4 K-split-3-chunks (final)", 4, 4);

        clear_accumulators;
        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                load_act(ii, kk, A[ii][kk]);
        for (jj = 0; jj < 4; jj = jj + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                load_wgt(jj, kk, B[kk][jj]);

        @(negedge clk);
        k_len = 4;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;

        repeat (2) @(negedge clk);
        if (busy !== 1'b1) begin
            $display("FAIL: case 7 expected busy before reset");
            errors = errors + 1;
        end
        rst_n = 1'b0;
        @(negedge clk);
        if (busy !== 1'b0 || done !== 1'b0) begin
            $display("FAIL: case 7 expected busy/done cleared by reset");
            errors = errors + 1;
        end else begin
            $display("PASS: case 7 reset clears busy/done mid-stream");
        end
        rst_n = 1'b1;
        @(negedge clk);

        for (ii = 0; ii < 4; ii = ii + 1)
            for (kk = 0; kk < 4; kk = kk + 1)
                A[ii][kk] = ii + kk + 1;
        for (kk = 0; kk < 4; kk = kk + 1)
            for (jj = 0; jj < 4; jj = jj + 1)
                B[kk][jj] = kk + jj + 1;
        compute_ref(4, 4, 4);

        clear_accumulators;
        load_tile(4);
        run_stream(4);
        check_all("4x4 reset-recovery", 4, 4);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
