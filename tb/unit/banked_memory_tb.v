`timescale 1ns/1ps

// Checks banked_memory independent bank access, same bank conflict handling with no dropped requests, address validation, and reset behavior.
module banked_memory_tb;

    reg clk = 0;
    always #5 clk = ~clk;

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

    task check_int(input [511:0] label, input signed [63:0] got, input signed [63:0] expected);
        begin
            if (got !== expected) begin
                $display("FAIL: %0s = %0d, expected %0d", label, got, expected);
                errors = errors + 1;
            end else begin
                $display("PASS: %0s = %0d", label, got);
            end
        end
    endtask

    reg rst_n;
    reg p0_en, p0_we; reg [5:0] p0_addr; reg signed [7:0] p0_wr_data;
    wire signed [7:0] p0_rd_data;
    wire p0_rd_valid, p0_stall;
    reg p1_en, p1_we; reg [5:0] p1_addr; reg signed [7:0] p1_wr_data;
    wire signed [7:0] p1_rd_data;
    wire p1_rd_valid, p1_stall;
    wire error;

    banked_memory #(.DATA_WIDTH(8), .NUM_BANKS(4), .BANK_DEPTH(12)) dut (
        .clk(clk), .rst_n(rst_n),
        .p0_en(p0_en), .p0_we(p0_we), .p0_addr(p0_addr), .p0_wr_data(p0_wr_data),
        .p0_rd_data(p0_rd_data), .p0_rd_valid(p0_rd_valid), .p0_stall(p0_stall),
        .p1_en(p1_en), .p1_we(p1_we), .p1_addr(p1_addr), .p1_wr_data(p1_wr_data),
        .p1_rd_data(p1_rd_data), .p1_rd_valid(p1_rd_valid), .p1_stall(p1_stall),
        .error(error));

    // address is {bank[1:0], local[3:0]}, bank 0 starts at 0, bank 1 at 16, bank 2 at 32, bank 3 at 48
    function [5:0] addr_of;
        input [1:0] bank;
        input [3:0] local_addr;
        addr_of = {bank, local_addr};
    endfunction

    integer i, p0_wins, p1_wins;

    initial begin
        errors = 0;
        rst_n=0; p0_en=0; p0_we=0; p0_addr=0; p0_wr_data=0;
        p1_en=0; p1_we=0; p1_addr=0; p1_wr_data=0;
        @(negedge clk);
        rst_n=1;
        @(negedge clk);

        p0_en=1; p0_we=1; p0_addr=addr_of(0,0); p0_wr_data=8'sd11;
        p1_en=1; p1_we=1; p1_addr=addr_of(1,0); p1_wr_data=8'sd22;
        @(negedge clk);
        p0_en=0; p1_en=0;
        check_bit("independent bank writes do not stall port0", p0_stall, 1'b0);
        check_bit("independent bank writes do not stall port1", p1_stall, 1'b0);

        p0_en=1; p0_we=0; p0_addr=addr_of(0,0);
        p1_en=1; p1_we=0; p1_addr=addr_of(1,0);
        @(negedge clk);
        p0_en=0; p1_en=0;
        check_int("port0 reads back its own bank", p0_rd_data, 64'sd11);
        check_int("port1 reads back its own bank concurrently", p1_rd_data, 64'sd22);
        check_bit("port0 rd_valid on independent bank access", p0_rd_valid, 1'b1);
        check_bit("port1 rd_valid on independent bank access", p1_rd_valid, 1'b1);

        p0_wins = 0; p1_wins = 0;
        for (i = 0; i < 6; i = i + 1) begin
            p0_en=1; p0_we=1; p0_addr=addr_of(2,0); p0_wr_data=8'sd1;
            p1_en=1; p1_we=1; p1_addr=addr_of(2,0); p1_wr_data=8'sd2;
            @(negedge clk);
            if (!p0_stall) p0_wins = p0_wins + 1;
            if (!p1_stall) p1_wins = p1_wins + 1;
            check_bit("same bank conflict stalls exactly one port", (p0_stall ^ p1_stall), 1'b1);
        end
        p0_en=0; p1_en=0;
        if (p0_wins == 0 || p1_wins == 0) begin
            $display("FAIL: same bank conflict starved one port, p0_wins=%0d p1_wins=%0d", p0_wins, p1_wins);
            errors = errors + 1;
        end else begin
            $display("PASS: same bank conflict resolved fairly, p0_wins=%0d p1_wins=%0d", p0_wins, p1_wins);
        end

        p0_en=1; p0_we=1; p0_addr=addr_of(3,5); p0_wr_data=8'sd77;
        p1_en=1; p1_we=1; p1_addr=addr_of(3,5); p1_wr_data=8'sd88;
        @(negedge clk);
        while (p0_stall) begin
            p0_en=1; p0_we=1; p0_addr=addr_of(3,5); p0_wr_data=8'sd77;
            p1_en=0;
            @(negedge clk);
        end
        p0_en=0; p1_en=0;
        p0_en=1; p0_we=0; p0_addr=addr_of(3,5);
        @(negedge clk);
        p0_en=0;
        check_int("a stalled request is eventually serviced, not dropped", p0_rd_data, 64'sd77);

        p0_en=1; p0_we=0; p0_addr=6'd60;
        @(negedge clk);
        p0_en=0;
        check_bit("out of range local offset raises error", error, 1'b1);
        check_bit("out of range access does not raise rd_valid", p0_rd_valid, 1'b0);

        rst_n = 0;
        @(negedge clk);
        check_bit("reset clears p0_rd_valid", p0_rd_valid, 1'b0);
        check_bit("reset clears p0_stall", p0_stall, 1'b0);
        rst_n = 1;
        @(negedge clk);
        p0_en=1; p0_we=0; p0_addr=addr_of(0,0);
        @(negedge clk);
        p0_en=0;
        check_int("memory contents survive reset", p0_rd_data, 64'sd11);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
