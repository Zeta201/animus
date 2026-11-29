`timescale 1ns/1ps

// unit level checks for gemm_output_adapter.v against a tiny mock c_rd responder that mirrors output_sram's one cycle registered latency and never stalls, so this test isolates the address decomposition itself, maps flat address 0 to row 0 col 0, address MAX_N-1 to row 0 col MAX_N-1, and address MAX_N to row 1 col 0, exactly matching out_sram_rd_addr_lin's row times MAX_N plus col encoding inside gemm_controller
module gemm_output_adapter_tb;

    localparam ACC_WIDTH = 32;
    localparam MAX_M     = 16;
    localparam MAX_N     = 16;
    localparam ROW_BITS  = $clog2(MAX_M);
    localparam COL_BITS  = $clog2(MAX_N);
    localparam ADDR_WIDTH = $clog2(MAX_M * MAX_N);

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n;

    reg  req_en;
    reg  [ADDR_WIDTH-1:0] req_addr;
    wire [ACC_WIDTH-1:0] rd_data;
    wire rd_valid;

    wire [ROW_BITS-1:0] c_rd_row;
    wire [COL_BITS-1:0] c_rd_col;
    wire c_rd_en;
    reg signed [ACC_WIDTH-1:0] c_rd_data;
    reg c_rd_valid;

    gemm_output_adapter #(
        .ACC_WIDTH(ACC_WIDTH), .MAX_M(MAX_M), .MAX_N(MAX_N)
    ) dut (
        .req_en(req_en), .req_addr(req_addr), .rd_data(rd_data), .rd_valid(rd_valid),
        .c_rd_row(c_rd_row), .c_rd_col(c_rd_col), .c_rd_en(c_rd_en),
        .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid)
    );

    // mock c_rd responder, one cycle registered latency, never stalls, data is a synthetic function of row and column so a test can check the adapter decoded the right coordinates just by looking at the returned value
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            c_rd_valid <= 1'b0;
            c_rd_data  <= 0;
        end else begin
            c_rd_valid <= c_rd_en;
            if (c_rd_en) c_rd_data <= c_rd_row * 32'sd100 + c_rd_col;
        end
    end

    integer errors;

    task check_int(input [511:0] label, input signed [31:0] got, input signed [31:0] expected);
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

    task do_read(input [ADDR_WIDTH-1:0] addr, output signed [ACC_WIDTH-1:0] data);
        begin
            req_en = 1'b1; req_addr = addr;
            @(negedge clk);
            req_en = 1'b0;
            while (!rd_valid) @(negedge clk);
            data = rd_data;
        end
    endtask

    reg signed [ACC_WIDTH-1:0] readback;

    initial begin
        errors = 0;
        rst_n = 0;
        req_en = 0; req_addr = 0;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        do_read(0, readback);
        check_int("flat address 0 decodes to row 0 col 0", readback, 32'sd0);

        do_read(MAX_N - 1, readback);
        check_int("flat address MAX_N minus 1 decodes to row 0 col MAX_N minus 1", readback, MAX_N - 1);

        do_read(MAX_N, readback);
        check_int("flat address MAX_N decodes to row 1 col 0", readback, 32'sd100);

        do_read(MAX_N + 3, readback);
        check_int("flat address MAX_N plus 3 decodes to row 1 col 3", readback, 32'sd103);

        do_read(2 * MAX_N + 5, readback);
        check_int("flat address two times MAX_N plus 5 decodes to row 2 col 5", readback, 32'sd205);

        rst_n = 0;
        @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        do_read(MAX_N + 1, readback);
        check_int("a read after reset still decodes correctly", readback, 32'sd101);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
