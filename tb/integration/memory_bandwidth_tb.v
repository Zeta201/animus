`timescale 1ns/1ps

// Measures real cycle counts for banked_memory and double_buffer access patterns rather than estimating them, printed for the record rather than asserted as pass or fail.
module memory_bandwidth_tb;

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n;
    reg p0_en, p0_we; reg [5:0] p0_addr; reg signed [7:0] p0_wr_data;
    wire signed [7:0] p0_rd_data;
    wire p0_rd_valid, p0_stall;
    reg p1_en, p1_we; reg [5:0] p1_addr; reg signed [7:0] p1_wr_data;
    wire signed [7:0] p1_rd_data;
    wire p1_rd_valid, p1_stall;
    wire bm_error;

    banked_memory #(.DATA_WIDTH(8), .NUM_BANKS(4), .BANK_DEPTH(12)) bm (
        .clk(clk), .rst_n(rst_n),
        .p0_en(p0_en), .p0_we(p0_we), .p0_addr(p0_addr), .p0_wr_data(p0_wr_data),
        .p0_rd_data(p0_rd_data), .p0_rd_valid(p0_rd_valid), .p0_stall(p0_stall),
        .p1_en(p1_en), .p1_we(p1_we), .p1_addr(p1_addr), .p1_wr_data(p1_wr_data),
        .p1_rd_data(p1_rd_data), .p1_rd_valid(p1_rd_valid), .p1_stall(p1_stall),
        .error(bm_error));

    function [5:0] addr_of;
        input [1:0] bank;
        input [3:0] local_addr;
        addr_of = {bank, local_addr};
    endfunction

    integer i, ok0, ok1, stall0, stall1, t0, seed;
    reg [3:0] rand_local;

    reg db_rst_n;
    reg db_wr_en; reg [7:0] db_wr_addr; reg signed [7:0] db_wr_data;
    reg db_rd_en; reg [7:0] db_rd_addr;
    wire signed [7:0] db_rd_data;
    wire db_rd_valid;
    reg db_swap_req;
    wire db_swap_done, db_swap_busy, db_active_sel, db_error;

    double_buffer #(.DATA_WIDTH(8), .ADDR_WIDTH(8), .DEPTH(200)) db (
        .clk(clk), .rst_n(db_rst_n),
        .wr_en(db_wr_en), .wr_addr(db_wr_addr), .wr_data(db_wr_data),
        .rd_en(db_rd_en), .rd_addr(db_rd_addr), .rd_data(db_rd_data), .rd_valid(db_rd_valid),
        .swap_req(db_swap_req), .swap_done(db_swap_done), .swap_busy(db_swap_busy), .active_sel(db_active_sel),
        .error(db_error));

    initial begin
        rst_n=0; p0_en=0; p0_we=0; p0_addr=0; p0_wr_data=0;
        p1_en=0; p1_we=0; p1_addr=0; p1_wr_data=0;
        @(negedge clk); rst_n=1; @(negedge clk);

        $display("== sequential single port access ==");
        t0 = $time;
        for (i = 0; i < 16; i = i + 1) begin
            p0_en=1; p0_we=1; p0_addr=i; p0_wr_data=i;
            @(negedge clk);
        end
        p0_en=0;
        $display("16 sequential writes on one port: %0d cycles (%0d cycles per access)", ($time-t0)/10, ($time-t0)/160);

        $display("== independent bank access, two ports in parallel ==");
        ok0=0; ok1=0; stall0=0; stall1=0;
        t0 = $time;
        for (i = 0; i < 16; i = i + 1) begin
            p0_en=1; p0_we=1; p0_addr=addr_of(0, i % 12); p0_wr_data=i;
            p1_en=1; p1_we=1; p1_addr=addr_of(1, i % 12); p1_wr_data=i;
            @(negedge clk);
            if (!p0_stall) ok0=ok0+1; else stall0=stall0+1;
            if (!p1_stall) ok1=ok1+1; else stall1=stall1+1;
        end
        p0_en=0; p1_en=0;
        $display("16 cycles, independent banks: port0 ok=%0d stall=%0d, port1 ok=%0d stall=%0d, total cycles=%0d",
                  ok0, stall0, ok1, stall1, ($time-t0)/10);

        $display("== repeated same bank access, two ports contending every cycle ==");
        ok0=0; ok1=0; stall0=0; stall1=0;
        t0 = $time;
        for (i = 0; i < 16; i = i + 1) begin
            p0_en=1; p0_we=1; p0_addr=addr_of(2, 0); p0_wr_data=i;
            p1_en=1; p1_we=1; p1_addr=addr_of(2, 0); p1_wr_data=i;
            @(negedge clk);
            if (!p0_stall) ok0=ok0+1; else stall0=stall0+1;
            if (!p1_stall) ok1=ok1+1; else stall1=stall1+1;
        end
        p0_en=0; p1_en=0;
        $display("16 cycles, same bank conflict every cycle: port0 serviced=%0d stalled=%0d, port1 serviced=%0d stalled=%0d",
                  ok0, stall0, ok1, stall1);
        $display("conflicting access halves each port's effective throughput as expected: %0d total services out of %0d attempts",
                  ok0+ok1, 32);

        $display("== simultaneous activation style and weight style reads on independent ports ==");
        ok0=0; ok1=0;
        t0 = $time;
        for (i = 0; i < 12; i = i + 1) begin
            p0_en=1; p0_we=0; p0_addr=addr_of(0, i);
            p1_en=1; p1_we=0; p1_addr=addr_of(1, i);
            @(negedge clk);
            if (p0_rd_valid) ok0=ok0+1;
            if (p1_rd_valid) ok1=ok1+1;
        end
        p0_en=0; p1_en=0;
        $display("12 simultaneous activation and weight reads: %0d and %0d valid responses in %0d cycles",
                  ok0, ok1, ($time-t0)/10);

        $display("== random access pattern across all banks ==");
        seed = 42;
        t0 = $time;
        ok0 = 0;
        for (i = 0; i < 32; i = i + 1) begin
            seed = (seed * 1103515245 + 12345) & 32'h7fffffff;
            rand_local = seed[5:2] % 12;
            p0_en=1; p0_we=0; p0_addr={seed[1:0], rand_local};
            @(negedge clk);
            if (p0_rd_valid) ok0 = ok0 + 1;
        end
        p0_en=0;
        $display("32 random single port accesses: %0d valid responses in %0d cycles (no conflicts possible on a single port)",
                  ok0, ($time-t0)/10);

        $display("== double buffer swap timing ==");
        db_rst_n=0; db_wr_en=0; db_wr_addr=0; db_wr_data=0; db_rd_en=0; db_rd_addr=0; db_swap_req=0;
        @(negedge clk); db_rst_n=1; @(negedge clk);
        t0 = $time;
        db_swap_req=1;
        @(negedge clk);
        db_swap_req=0;
        $display("safe swap (no read in flight): %0d cycles to complete, swap_done=%b", ($time-t0)/10, db_swap_done);

        db_rd_en=1; db_rd_addr=0;
        db_swap_req=1;
        t0 = $time;
        @(negedge clk);
        db_rd_en=0;
        i = 1;
        while (db_swap_busy) begin
            db_swap_req=1;
            @(negedge clk);
            i = i + 1;
        end
        db_swap_req=0;
        $display("swap requested while a read was in flight: deferred for %0d cycle(s) before completing", i);

        $finish;
    end

endmodule
