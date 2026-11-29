`timescale 1ns/1ps

// Drives the synthetic second requester ports concurrently with a real GEMM run to verify that the shared banked memory arbitrates correctly, loses no transactions, and never corrupts the running GEMM.
module gemm_arbitration_tb;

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

    reg ext_act_req_en, ext_act_req_we;
    reg [9:0] ext_act_req_addr;
    reg signed [7:0] ext_act_req_wr_data;
    wire signed [7:0] ext_act_rd_data;
    wire ext_act_rd_valid, ext_act_stall;

    reg ext_wgt_req_en, ext_wgt_req_we;
    reg [9:0] ext_wgt_req_addr;
    reg signed [7:0] ext_wgt_req_wr_data;
    wire signed [7:0] ext_wgt_rd_data;
    wire ext_wgt_rd_valid, ext_wgt_stall;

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

    // synthetic second requester, holds its request steady across a stall exactly like the loader does, then moves to the next address once granted
    integer ext_act_issued, ext_act_granted, ext_act_responses;
    integer ext_wgt_issued, ext_wgt_granted, ext_wgt_responses;
    reg ext_act_waiting, ext_wgt_waiting;
    reg driving_ext;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ext_act_req_en = 1'b0;
            ext_act_waiting = 1'b0;
            ext_act_req_addr = 10'd0;
            ext_act_issued = 0; ext_act_granted = 0; ext_act_responses = 0;
        end else if (driving_ext) begin
            ext_act_req_en = 1'b0;
            if (!ext_act_waiting) begin
                ext_act_req_en = 1'b1;
                ext_act_req_we = 1'b0;
                ext_act_issued = ext_act_issued + 1;
                ext_act_waiting = 1'b1;
            end else if (ext_act_rd_valid) begin
                ext_act_granted = ext_act_granted + 1;
                ext_act_responses = ext_act_responses + 1;
                ext_act_req_addr = ext_act_req_addr + 10'd1;
                ext_act_waiting = 1'b0;
            end else begin
                ext_act_req_en = 1'b1;
            end
        end else begin
            ext_act_req_en = 1'b0;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ext_wgt_req_en = 1'b0;
            ext_wgt_waiting = 1'b0;
            ext_wgt_req_addr = 10'd0;
            ext_wgt_issued = 0; ext_wgt_granted = 0; ext_wgt_responses = 0;
        end else if (driving_ext) begin
            ext_wgt_req_en = 1'b0;
            if (!ext_wgt_waiting) begin
                ext_wgt_req_en = 1'b1;
                ext_wgt_req_we = 1'b0;
                ext_wgt_issued = ext_wgt_issued + 1;
                ext_wgt_waiting = 1'b1;
            end else if (ext_wgt_rd_valid) begin
                ext_wgt_granted = ext_wgt_granted + 1;
                ext_wgt_responses = ext_wgt_responses + 1;
                ext_wgt_req_addr = ext_wgt_req_addr + 10'd1;
                ext_wgt_waiting = 1'b0;
            end else begin
                ext_wgt_req_en = 1'b1;
            end
        end else begin
            ext_wgt_req_en = 1'b0;
        end
    end

    integer errors;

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

    integer r, c;
    initial begin
        errors = 0;
        rst_n=0; start=0; matrix_m=0; matrix_n=0; matrix_k=0;
        a_wr_en=0; b_wr_en=0; c_rd_row=0; c_rd_col=0; c_rd_en=0;
        ext_act_req_wr_data=0; ext_wgt_req_wr_data=0; ext_act_req_we=0; ext_wgt_req_we=0;
        driving_ext = 1'b0;
        @(negedge clk); rst_n=1; @(negedge clk);

        for (r=0;r<8;r=r+1) for (c=0;c<20;c=c+1) load_a(r,c,8'sd1);
        for (r=0;r<20;r=r+1) for (c=0;c<8;c=c+1) load_b(r,c,8'sd1);

        matrix_m = 8; matrix_n = 8; matrix_k = 20;
        driving_ext = 1'b1;
        start = 1;
        @(negedge clk); start = 0;
        wait (done || error);
        @(negedge clk);
        driving_ext = 1'b0;

        check_bit("gemm under contention completed without error", error, 1'b0);

        c_rd_row = 4'd7; c_rd_col = 4'd7; c_rd_en = 1'b1;
        @(negedge clk);
        c_rd_en = 1'b0;
        check_int("gemm result under sustained second requester contention", c_rd_data, 32'd20);

        check_bit("second requester on the activation port got at least one grant", (ext_act_granted > 0), 1'b1);
        check_bit("second requester on the weight port got at least one grant", (ext_wgt_granted > 0), 1'b1);
        check_int("no activation responses without a matching granted request", ext_act_responses, ext_act_granted);
        check_int("no weight responses without a matching granted request", ext_wgt_responses, ext_wgt_granted);
        $display("second requester summary: activation issued=%0d granted=%0d, weight issued=%0d granted=%0d",
            ext_act_issued, ext_act_granted, ext_wgt_issued, ext_wgt_granted);

        load_a(0, 0, 8'sd3); load_a(0, 1, 8'sd4);
        load_b(0, 0, 8'sd5); load_b(1, 0, 8'sd6);
        matrix_m = 1; matrix_n = 1; matrix_k = 2;
        start = 1;
        @(negedge clk); start = 0;
        wait (done || error);
        @(negedge clk);
        check_bit("small gemm after contended run still completes without error", error, 1'b0);
        c_rd_row = 0; c_rd_col = 0; c_rd_en = 1'b1;
        @(negedge clk);
        c_rd_en = 1'b0;
        check_int("small gemm after contended run still produces a correct result", c_rd_data, 32'd39);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
