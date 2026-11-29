`timescale 1ns/1ps

// Unit level checks for gemm_controller.v covering reset, config validation, tiling math, accumulator clear timing, feeder error handling, and recovery.
module gemm_controller_tb;

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n, start;
    reg [15:0] matrix_m, matrix_n, matrix_k;
    reg                        a_wr_en;
    reg [3:0]                  a_wr_row;
    reg [4:0]                  a_wr_k;
    reg signed [7:0]           a_wr_data;
    reg                        b_wr_en;
    reg [4:0]                  b_wr_k;
    reg [3:0]                  b_wr_col;
    reg signed [7:0]           b_wr_data;
    wire busy, done, error;
    wire [2:0] error_code;
    reg [3:0] c_rd_row, c_rd_col;
    reg c_rd_en;
    wire signed [31:0] c_rd_data;
    wire c_rd_valid;

    reg ext_act_req_en, ext_act_req_we;
    reg [8:0] ext_act_req_addr;
    reg signed [7:0] ext_act_req_wr_data;
    wire signed [7:0] ext_act_rd_data;
    wire ext_act_rd_valid, ext_act_stall;

    reg ext_wgt_req_en, ext_wgt_req_we;
    reg [8:0] ext_wgt_req_addr;
    reg signed [7:0] ext_wgt_req_wr_data;
    wire signed [7:0] ext_wgt_rd_data;
    wire ext_wgt_rd_valid, ext_wgt_stall;

    gemm_controller dut (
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

    integer errors;
    integer acc_clear_pulses;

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

    task load_a(input [3:0] row, input [4:0] k, input signed [7:0] d);
        begin a_wr_en=1; a_wr_row=row; a_wr_k=k; a_wr_data=d; @(negedge clk); a_wr_en=0; end
    endtask
    task load_b(input [4:0] k, input [3:0] col, input signed [7:0] d);
        begin b_wr_en=1; b_wr_k=k; b_wr_col=col; b_wr_data=d; @(negedge clk); b_wr_en=0; end
    endtask
    task do_read(input [3:0] row, input [3:0] col);
        begin c_rd_row=row; c_rd_col=col; c_rd_en=1; @(negedge clk); c_rd_en=0; end
    endtask

    always @(posedge clk) if (dut.array_acc_clear) acc_clear_pulses = acc_clear_pulses + 1;

    initial begin
        errors = 0;
        acc_clear_pulses = 0;
        rst_n = 0; start = 0; matrix_m = 0; matrix_n = 0; matrix_k = 0;
        a_wr_en = 0; b_wr_en = 0; c_rd_row = 0; c_rd_col = 0; c_rd_en = 0;
        ext_act_req_en = 0; ext_act_req_we = 0; ext_act_req_addr = 0; ext_act_req_wr_data = 0;
        ext_wgt_req_en = 0; ext_wgt_req_we = 0; ext_wgt_req_addr = 0; ext_wgt_req_wr_data = 0;
        @(negedge clk);
        check_bit("reset: busy", busy, 1'b0);
        check_bit("reset: done", done, 1'b0);
        check_bit("reset: error", error, 1'b0);
        rst_n = 1;
        @(negedge clk);

        matrix_m = 0; matrix_n = 4; matrix_k = 4;
        start = 1;
        @(negedge clk); start = 0;
        wait (error);
        check_int("M=0: error_code", error_code, 32'd1);
        @(negedge clk);
        check_bit("M=0: busy returns to 0", busy, 1'b0);

        matrix_m = 4; matrix_n = 0; matrix_k = 4;
        start = 1;
        @(negedge clk); start = 0;
        wait (error);
        check_int("N=0: error_code", error_code, 32'd1);
        @(negedge clk);

        matrix_m = 4; matrix_n = 4; matrix_k = 0;
        start = 1;
        @(negedge clk); start = 0;
        wait (error);
        check_int("K=0: error_code", error_code, 32'd1);
        @(negedge clk);

        matrix_m = 17; matrix_n = 4; matrix_k = 4;
        start = 1;
        @(negedge clk); start = 0;
        wait (error);
        check_int("M>MAX_M: error_code", error_code, 32'd2);
        @(negedge clk);

        load_a(0, 0, 8'sd2); load_a(0, 1, 8'sd3);
        load_a(1, 0, 8'sd4); load_a(1, 1, 8'sd5);
        load_b(0, 0, 8'sd6); load_b(0, 1, 8'sd7);
        load_b(1, 0, 8'sd8); load_b(1, 1, 8'sd9);

        matrix_m = 2; matrix_n = 2; matrix_k = 2;
        start = 1;
        @(negedge clk);
        check_bit("valid config: busy asserted immediately", busy, 1'b1);
        start = 0;

        wait (done);
        check_int("m_tiles for M=2,ARRAY_ROWS=4", dut.m_tiles, 32'd1);
        check_int("n_tiles for N=2,ARRAY_COLS=4", dut.n_tiles, 32'd1);
        check_int("k_tiles for K=2,K_MAX=16", dut.k_tiles, 32'd1);
        @(negedge clk);
        do_read(0, 0); check_bit("C[0][0] rd_valid", c_rd_valid, 1'b1); check_int("C[0][0]", c_rd_data, 32'd36);
        do_read(0, 1); check_int("C[0][1]", c_rd_data, 32'd41);
        do_read(1, 0); check_int("C[1][0]", c_rd_data, 32'd64);
        do_read(1, 1); check_int("C[1][1]", c_rd_data, 32'd73);

        load_a(0, 0, 8'sd1); load_a(1, 0, 8'sd1);
        load_a(2, 0, 8'sd1); load_a(3, 0, 8'sd1);
        load_a(4, 0, 8'sd1); load_a(5, 0, 8'sd1);
        load_a(6, 0, 8'sd1); load_a(7, 0, 8'sd1);
        load_b(0, 0, 8'sd1); load_b(0, 1, 8'sd1); load_b(0, 2, 8'sd1); load_b(0, 3, 8'sd1);

        acc_clear_pulses = 0;
        matrix_m = 8; matrix_n = 4; matrix_k = 1;
        start = 1;
        @(negedge clk); start = 0;

        start = 1;
        matrix_m = 1; matrix_n = 1; matrix_k = 1;
        @(negedge clk); start = 0;

        wait (done);
        check_int("acc_clear pulses for 2 output tiles (start-while-busy ignored)", acc_clear_pulses, 32'd2);
        @(negedge clk);
        do_read(0, 0); check_int("multi-tile C[0][0] (start-while-busy did not corrupt run)", c_rd_data, 32'd1);
        do_read(7, 3); check_int("multi-tile C[7][3]", c_rd_data, 32'd1);

        load_a(0, 0, 8'sd5);
        load_b(0, 0, 8'sd6);
        matrix_m = 1; matrix_n = 1; matrix_k = 1;
        start = 1;
        @(negedge clk); start = 0;

        wait (dut.state === dut.ST_WAIT_FEEDER);
        force dut.u_feeder.error = 1'b1;
        @(negedge clk);
        release dut.u_feeder.error;
        wait (error);
        check_int("injected feeder error: error_code", error_code, 32'd3);
        @(negedge clk);
        check_bit("injected feeder error: busy returns to 0", busy, 1'b0);

        load_a(0, 0, 8'sd5);
        load_b(0, 0, 8'sd6);
        matrix_m = 1; matrix_n = 1; matrix_k = 1;
        start = 1;
        @(negedge clk); start = 0;
        wait (done);
        @(negedge clk);
        do_read(0, 0); check_int("recovery after error", c_rd_data, 32'd30);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
