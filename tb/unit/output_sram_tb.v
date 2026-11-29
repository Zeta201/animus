`timescale 1ns/1ps

// Checks output_sram basic read and write, address validation, and reset behavior at INT32 width.
module output_sram_tb;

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
    reg wr_en; reg [7:0] wr_addr; reg signed [31:0] wr_data;
    reg rd_en; reg [7:0] rd_addr;
    wire signed [31:0] rd_data;
    wire rd_valid, error;

    output_sram #(.DATA_WIDTH(32), .ADDR_WIDTH(8), .DEPTH(176)) dut (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data), .rd_valid(rd_valid),
        .error(error));

    task do_write(input [7:0] addr, input signed [31:0] data);
        begin wr_en=1; wr_addr=addr; wr_data=data; @(negedge clk); wr_en=0; end
    endtask
    task do_read(input [7:0] addr);
        begin rd_en=1; rd_addr=addr; @(negedge clk); rd_en=0; end
    endtask

    initial begin
        errors = 0;
        rst_n=0; wr_en=0; wr_addr=0; wr_data=0; rd_en=0; rd_addr=0;
        @(negedge clk);
        check_bit("reset rd_valid", rd_valid, 1'b0);
        check_bit("reset error", error, 1'b0);
        rst_n=1;
        @(negedge clk);

        do_write(8'd10, 32'sd123456);
        do_read(8'd10);
        check_int("write and read back a GEMM scale accumulator value", rd_data, 64'sd123456);

        do_write(8'd0, -32'sd2000000);
        do_read(8'd0);
        check_int("negative INT32 at address zero", rd_data, -64'sd2000000);

        do_write(8'd175, 32'sd999);
        do_read(8'd175);
        check_int("final valid address", rd_data, 64'sd999);

        wr_en=1; wr_addr=8'd200; wr_data=32'sd1;
        @(negedge clk);
        wr_en=0;
        check_bit("out of range write raises error", error, 1'b1);

        rd_en=1; rd_addr=8'd200;
        @(negedge clk);
        rd_en=0;
        check_bit("out of range read raises error", error, 1'b1);
        check_bit("out of range read does not raise rd_valid", rd_valid, 1'b0);

        rst_n = 0;
        @(negedge clk);
        check_bit("reset clears rd_valid", rd_valid, 1'b0);
        rst_n = 1;
        @(negedge clk);
        do_read(8'd10);
        check_int("memory contents survive reset", rd_data, 64'sd123456);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
