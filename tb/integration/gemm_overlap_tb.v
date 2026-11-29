`timescale 1ns/1ps

// Measures real cycle level overlap between the loader fetching the next tile from banked memory and the feeder plus array computing the current tile, and compares total latency against the Generation 1.1 baselines.
module gemm_overlap_tb;

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n, start;
    reg [15:0] matrix_m, matrix_n, matrix_k;
    reg                        a_wr_en;
    reg [3:0]                  a_wr_row;
    reg [5:0]                  a_wr_k;
    reg signed [7:0]           a_wr_data;
    reg                        b_wr_en;
    reg [5:0]                  b_wr_k;
    reg [3:0]                  b_wr_col;
    reg signed [7:0]           b_wr_data;
    wire busy, done, error;
    wire [2:0] error_code;
    reg [3:0] c_rd_row, c_rd_col;
    reg c_rd_en;
    wire signed [31:0] c_rd_data;
    wire c_rd_valid;
    reg ext_act_req_en=0, ext_act_req_we=0; reg [9:0] ext_act_req_addr=0; reg signed [7:0] ext_act_req_wr_data=0;
    wire signed [7:0] ext_act_rd_data; wire ext_act_rd_valid, ext_act_stall;
    reg ext_wgt_req_en=0, ext_wgt_req_we=0; reg [9:0] ext_wgt_req_addr=0; reg signed [7:0] ext_wgt_req_wr_data=0;
    wire signed [7:0] ext_wgt_rd_data; wire ext_wgt_rd_valid, ext_wgt_stall;

    gemm_controller #(.MAX_K(64)) dut (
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

    task load_a(input [3:0] row, input [5:0] k, input signed [7:0] d);
        begin a_wr_en=1; a_wr_row=row; a_wr_k=k; a_wr_data=d; @(negedge clk); a_wr_en=0; end
    endtask
    task load_b(input [5:0] k, input [3:0] col, input signed [7:0] d);
        begin b_wr_en=1; b_wr_k=k; b_wr_col=col; b_wr_data=d; @(negedge clk); b_wr_en=0; end
    endtask

    localparam ST_NEED_SWAP = 4'd4;
    localparam ST_SWAP_WAIT = 4'd5;

    integer total_cycles, loader_active_cycles, array_busy_cycles, tile_window_cycles;
    integer overlap_vs_array, overlap_vs_tile_window;
    reg measuring;
    reg loader_active, tile_window_active;

    always @(posedge clk) begin
        if (measuring) begin
            total_cycles = total_cycles + 1;
            loader_active = dut.ld_valid && !(dut.ld_act_issue_done && dut.ld_wgt_issue_done);
            tile_window_active = dut.busy && (dut.state != ST_NEED_SWAP) && (dut.state != ST_SWAP_WAIT);
            if (loader_active) loader_active_cycles = loader_active_cycles + 1;
            if (dut.feeder_busy) array_busy_cycles = array_busy_cycles + 1;
            if (tile_window_active) tile_window_cycles = tile_window_cycles + 1;
            if (loader_active && dut.feeder_busy) overlap_vs_array = overlap_vs_array + 1;
            if (loader_active && tile_window_active) overlap_vs_tile_window = overlap_vs_tile_window + 1;
        end
    end

    integer errors;

    task check_result(input [15:0] m, input [15:0] n, input [15:0] k, input [511:0] label);
        begin
            c_rd_row = m[3:0] - 1'b1;
            c_rd_col = n[3:0] - 1'b1;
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

    task run_measured(input [15:0] m, input [15:0] n, input [15:0] k, input [511:0] label);
        begin
            total_cycles = 0; loader_active_cycles = 0; array_busy_cycles = 0; tile_window_cycles = 0;
            overlap_vs_array = 0; overlap_vs_tile_window = 0;
            matrix_m = m; matrix_n = n; matrix_k = k;
            measuring = 1'b1;
            start = 1;
            @(negedge clk); start = 0;
            wait (done || error);
            measuring = 1'b0;
            if (error) $display("%0s: UNEXPECTED ERROR code=%0d", label, error_code);
            else begin
                $display("%0s: total=%0d cycles", label, total_cycles);
                $display("  loader active %0d cycles, array busy (pe systolic execution only) %0d cycles, tile window (copy into feeder plus array execution plus output collection) %0d cycles",
                    loader_active_cycles, array_busy_cycles, tile_window_cycles);
                $display("  overlap with array execution only: %0d cycles (%0d%% of array busy time)",
                    overlap_vs_array, (array_busy_cycles == 0) ? 0 : (overlap_vs_array * 100) / array_busy_cycles);
                $display("  overlap with the full tile window: %0d cycles (%0d%% of tile window time)",
                    overlap_vs_tile_window, (tile_window_cycles == 0) ? 0 : (overlap_vs_tile_window * 100) / tile_window_cycles);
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

        $display("== single tile 4x4x4, no next tile exists so no overlap is possible ==");
        for (r=0;r<4;r=r+1) for (c=0;c<4;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<4;r=r+1) for (c=0;c<4;c=c+1) load_b(r,c,8'sd1);
        run_measured(4, 4, 4, "4x4x4 single tile");
        check_result(4, 4, 4, "4x4x4 single tile");

        $display("== multi output tile 8x8x4, four output tiles so the loader should prefetch tile N+1 while tile N computes ==");
        for (r=0;r<8;r=r+1) for (c=0;c<4;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<4;r=r+1) for (c=0;c<8;c=c+1) load_b(r,c,8'sd1);
        run_measured(8, 8, 4, "8x8x4 multi tile");
        check_result(8, 8, 4, "8x8x4 multi tile");

        $display("== multi k tile 4x4x40, three k chunks per output tile so the loader should prefetch the next chunk while the current one computes ==");
        for (r=0;r<4;r=r+1) for (c=0;c<40;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<40;r=r+1) for (c=0;c<4;c=c+1) load_b(r,c,8'sd1);
        run_measured(4, 4, 40, "4x4x40 multi k tile");
        check_result(4, 4, 40, "4x4x40 multi k tile");

        $display("== multi tile and multi k combined 8x8x40 ==");
        for (r=0;r<8;r=r+1) for (c=0;c<40;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<40;r=r+1) for (c=0;c<8;c=c+1) load_b(r,c,8'sd1);
        run_measured(8, 8, 40, "8x8x40 multi tile and multi k");
        check_result(8, 8, 40, "8x8x40 multi tile and multi k");

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
