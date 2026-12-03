`timescale 1ns/1ps

// Establishes baseline throughput and utilization numbers for the current 4x4 PE array before any array scaling work begins, measuring real cycle counts and achieved macs per cycle against the array's theoretical peak across a sweep of problem sizes from array sized up to a size dominated by tiling and k chunking rather than pipeline fill and drain overhead. This is the reference point generation 2's larger array sizes get compared against. Correctness is a basic sanity check here, not the point, tiled_gemm_tb.v already covers correctness exhaustively.
module pe_array_benchmark_tb;

    localparam ARRAY_ROWS = 4;
    localparam ARRAY_COLS = 4;
    localparam PEAK_MACS_PER_CYCLE = ARRAY_ROWS * ARRAY_COLS;

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n, start;
    reg [15:0] matrix_m, matrix_n, matrix_k;
    reg                        a_wr_en;
    reg [5:0]                  a_wr_row;
    reg [5:0]                  a_wr_k;
    reg signed [7:0]           a_wr_data;
    reg                        b_wr_en;
    reg [5:0]                  b_wr_k;
    reg [5:0]                  b_wr_col;
    reg signed [7:0]           b_wr_data;
    wire busy, done, error;
    wire [2:0] error_code;
    reg [5:0] c_rd_row, c_rd_col;
    reg c_rd_en;
    wire signed [31:0] c_rd_data;
    wire c_rd_valid;
    reg ext_act_req_en=0, ext_act_req_we=0; reg [11:0] ext_act_req_addr=0; reg signed [7:0] ext_act_req_wr_data=0;
    wire signed [7:0] ext_act_rd_data; wire ext_act_rd_valid, ext_act_stall;
    reg ext_wgt_req_en=0, ext_wgt_req_we=0; reg [11:0] ext_wgt_req_addr=0; reg signed [7:0] ext_wgt_req_wr_data=0;
    wire signed [7:0] ext_wgt_rd_data; wire ext_wgt_rd_valid, ext_wgt_stall;

    gemm_controller #(.ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS), .MAX_M(64), .MAX_N(64), .MAX_K(64)) dut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .matrix_m(matrix_m), .matrix_n(matrix_n), .matrix_k(matrix_k),
        .a_wr_en(a_wr_en), .a_wr_row(a_wr_row), .a_wr_k(a_wr_k), .a_wr_data(a_wr_data),
        .b_wr_en(b_wr_en), .b_wr_k(b_wr_k), .b_wr_col(b_wr_col), .b_wr_data(b_wr_data),
        .busy(busy), .done(done), .error(error), .error_code(error_code),
        .c_rd_row(c_rd_row), .c_rd_col(c_rd_col), .c_rd_en(c_rd_en), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid),
        .ext_act_req_en(ext_act_req_en), .ext_act_req_we(ext_act_req_we), .ext_act_req_addr(ext_act_req_addr),
        .ext_act_req_wr_data(ext_act_req_wr_data), .ext_act_rd_data(ext_act_rd_data),
        .ext_act_rd_valid(ext_act_rd_valid), .ext_act_stall(ext_act_stall),
        .ext_wgt_req_en(ext_wgt_req_en), .ext_wgt_req_we(ext_wgt_req_we), .ext_wgt_req_addr(ext_wgt_req_addr),
        .ext_wgt_req_wr_data(ext_wgt_req_wr_data), .ext_wgt_rd_data(ext_wgt_rd_data),
        .ext_wgt_rd_valid(ext_wgt_rd_valid), .ext_wgt_stall(ext_wgt_stall)
    );

    task load_a(input [5:0] row, input [5:0] k, input signed [7:0] d);
        begin a_wr_en=1; a_wr_row=row; a_wr_k=k; a_wr_data=d; @(negedge clk); a_wr_en=0; end
    endtask
    task load_b(input [5:0] k, input [5:0] col, input signed [7:0] d);
        begin b_wr_en=1; b_wr_k=k; b_wr_col=col; b_wr_data=d; @(negedge clk); b_wr_en=0; end
    endtask

    integer total_cycles;
    reg measuring;

    always @(posedge clk) begin
        if (measuring) total_cycles = total_cycles + 1;
    end

    integer errors;

    // every case below loads a matrix of all ones, so C[i][j] always equals k regardless of m or n, a cheap correctness invariant across the whole sweep without needing a reference model here
    task check_result(input [15:0] m, input [15:0] n, input [15:0] k, input [511:0] label);
        begin
            c_rd_row = m - 16'd1;
            c_rd_col = n - 16'd1;
            c_rd_en = 1'b1;
            @(negedge clk);
            c_rd_en = 1'b0;
            if (!c_rd_valid || c_rd_data !== k) begin
                $display("FAIL %0s: C[last][last]=%0d valid=%b expected %0d", label, c_rd_data, c_rd_valid, k);
                errors = errors + 1;
            end else begin
                $display("PASS %0s: C[last][last]=%0d matches expected %0d", label, c_rd_data, k);
            end
        end
    endtask

    task run_benchmark(input [15:0] m, input [15:0] n, input [15:0] k, input [511:0] label);
        integer total_macs;
        integer achieved_x1000;
        integer util_pct_x10;
        begin
            total_cycles = 0;
            matrix_m = m; matrix_n = n; matrix_k = k;
            measuring = 1'b1;
            start = 1;
            @(negedge clk); start = 0;
            wait (done || error);
            measuring = 1'b0;
            if (error) begin
                $display("%0s: UNEXPECTED ERROR code=%0d", label, error_code);
            end else begin
                // computed through 32 bit integer locals rather than inline in the m*n*k expression itself, m, n and k are 16 bit regs and an inline m*n*k inside $display is self determined at that same 16 bit width, which silently wraps for the larger cases below
                total_macs     = m * n * k;
                achieved_x1000 = (total_macs * 1000) / total_cycles;
                util_pct_x10   = (achieved_x1000 * 1000) / (PEAK_MACS_PER_CYCLE * 100);
                $display("%0s: m=%0d n=%0d k=%0d macs=%0d cycles=%0d achieved=%0d.%03d macs/cycle peak=%0d macs/cycle utilization=%0d.%01d%%",
                    label, m, n, k, total_macs, total_cycles,
                    achieved_x1000/1000, achieved_x1000%1000,
                    PEAK_MACS_PER_CYCLE,
                    util_pct_x10/10, util_pct_x10%10);
            end
            @(negedge clk);
        end
    endtask

    integer r, c;
    initial begin
        errors = 0;
        rst_n=0; start=0; matrix_m=0; matrix_n=0; matrix_k=0; measuring=0;
        a_wr_en=0; b_wr_en=0; c_rd_row=0; c_rd_col=0; c_rd_en=0;
        @(negedge clk); rst_n=1; @(negedge clk);

        $display("== 4x4 PE array baseline, peak %0d macs per cycle ==", PEAK_MACS_PER_CYCLE);

        for (r=0;r<4;r=r+1) for (c=0;c<4;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<4;r=r+1) for (c=0;c<4;c=c+1) load_b(r,c,8'sd1);
        run_benchmark(4, 4, 4, "4x4x4");
        check_result(4, 4, 4, "4x4x4");

        for (r=0;r<4;r=r+1) for (c=0;c<16;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<16;r=r+1) for (c=0;c<4;c=c+1) load_b(r,c,8'sd1);
        run_benchmark(4, 4, 16, "4x4x16");
        check_result(4, 4, 16, "4x4x16");

        for (r=0;r<16;r=r+1) for (c=0;c<16;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<16;r=r+1) for (c=0;c<16;c=c+1) load_b(r,c,8'sd1);
        run_benchmark(16, 16, 16, "16x16x16");
        check_result(16, 16, 16, "16x16x16");

        for (r=0;r<32;r=r+1) for (c=0;c<32;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<32;r=r+1) for (c=0;c<32;c=c+1) load_b(r,c,8'sd1);
        run_benchmark(32, 32, 32, "32x32x32");
        check_result(32, 32, 32, "32x32x32");

        for (r=0;r<64;r=r+1) for (c=0;c<64;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<64;r=r+1) for (c=0;c<64;c=c+1) load_b(r,c,8'sd1);
        run_benchmark(64, 64, 64, "64x64x64");
        check_result(64, 64, 64, "64x64x64");

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
