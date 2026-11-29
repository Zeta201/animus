`timescale 1ns/1ps

// unit level checks for gemm_input_adapter.v against a tiny mock bank port that can be forced to stall on command, mirroring banked_memory's registered stall timing, so the adapter's retry logic is genuinely exercised rather than just the easy always accepted case
module gemm_input_adapter_tb;

    localparam DATA_WIDTH = 8;
    localparam ADDR_WIDTH = 9;
    localparam FIFO_DEPTH = 4;

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n;

    reg  mem_en, mem_we;
    reg  [ADDR_WIDTH-1:0] mem_addr;
    reg  [DATA_WIDTH-1:0] mem_wr_data;
    wire overflow;

    wire req_en, req_we;
    wire [ADDR_WIDTH-1:0] req_addr;
    wire [DATA_WIDTH-1:0] req_wr_data;
    reg  req_stall;

    gemm_input_adapter #(
        .DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .FIFO_DEPTH(FIFO_DEPTH)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .mem_en(mem_en), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wr_data(mem_wr_data), .overflow(overflow),
        .req_en(req_en), .req_we(req_we), .req_addr(req_addr), .req_wr_data(req_wr_data), .req_stall(req_stall)
    );

    // a tiny mock bank port, registered stall exactly like banked_memory's own p1_stall timing, driven by a scripted force_conflict so specific attempts can be made to fail and retry on purpose
    reg force_conflict;
    reg [DATA_WIDTH-1:0] mem_model [0:(1<<ADDR_WIDTH)-1];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            req_stall <= 1'b0;
        end else begin
            req_stall <= req_en && force_conflict;
            if (req_en && req_we && !force_conflict) mem_model[req_addr] <= req_wr_data;
        end
    end

    integer errors;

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

    task do_write(input [ADDR_WIDTH-1:0] addr, input [DATA_WIDTH-1:0] data);
        begin
            mem_en = 1'b1; mem_we = 1'b1; mem_addr = addr; mem_wr_data = data;
            @(negedge clk);
            mem_en = 1'b0; mem_we = 1'b0;
        end
    endtask

    integer i;

    initial begin
        errors = 0;
        rst_n = 0;
        mem_en = 0; mem_we = 0; mem_addr = 0; mem_wr_data = 0;
        force_conflict = 0;
        for (i = 0; i < (1<<ADDR_WIDTH); i = i + 1) mem_model[i] = 0;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        // a write that is forced to stall for a few cycles must retry rather than being silently dropped
        force_conflict = 1'b1;
        do_write(9'd10, 8'd42);
        repeat (3) @(negedge clk);
        check_int("a stalled write has not landed yet", mem_model[10], 0);
        force_conflict = 1'b0;
        while (mem_model[10] !== 8'd42) @(negedge clk);
        check_int("the stalled write eventually lands once the conflict clears", mem_model[10], 8'd42);
        repeat (3) @(negedge clk);

        force_conflict = 1'b1;
        do_write(9'd20, 8'd1);
        do_write(9'd21, 8'd2);
        do_write(9'd22, 8'd3);
        do_write(9'd23, 8'd4);
        #1;
        check_bit("fifo depth worth of writes queued without overflow", overflow, 1'b0);
        mem_en = 1'b1; mem_we = 1'b1; mem_addr = 9'd99; mem_wr_data = 8'd99;
        @(negedge clk);
        check_bit("one more write than the fifo can hold is reported as an overflow", overflow, 1'b1);
        mem_en = 1'b0; mem_we = 1'b0;
        force_conflict = 1'b0;
        while (mem_model[23] !== 8'd4) @(negedge clk);
        check_int("every queued write still lands correctly, first", mem_model[20], 8'd1);
        check_int("every queued write still lands correctly, last", mem_model[23], 8'd4);

        do_write(9'd30, 8'd7);
        while (mem_model[30] !== 8'd7) @(negedge clk);
        check_int("an uncontested write lands correctly", mem_model[30], 8'd7);

        rst_n = 0;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        mem_model[40] = 0;
        do_write(9'd40, 8'd55);
        while (mem_model[40] !== 8'd55) @(negedge clk);
        check_int("a write after reset still lands correctly", mem_model[40], 8'd55);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
