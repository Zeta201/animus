`timescale 1ns/1ps

// Checks weight_sram basic read and write, address validation, and reset behavior.
module weight_sram_tb;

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
    reg wr_en; reg [7:0] wr_addr; reg signed [7:0] wr_data;
    reg rd_en; reg [7:0] rd_addr;
    wire signed [7:0] rd_data;
    wire rd_valid, error;

    weight_sram #(.DATA_WIDTH(8), .ADDR_WIDTH(8), .DEPTH(200)) dut (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data), .rd_valid(rd_valid),
        .error(error));

    task do_write(input [7:0] addr, input signed [7:0] data);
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

        do_write(8'd10, 8'sd42);
        do_read(8'd10);
        check_int("write and read back", rd_data, 64'sd42);
        check_bit("rd_valid after legitimate read", rd_valid, 1'b1);

        do_write(8'd0, -8'sd128);
        do_read(8'd0);
        check_int("signed minus 128 at address zero", rd_data, -64'sd128);

        do_write(8'd199, 8'sd127);
        do_read(8'd199);
        check_int("signed 127 at final valid address", rd_data, 64'sd127);

        wr_en=1; wr_addr=8'd250; wr_data=8'sd1;
        @(negedge clk);
        wr_en=0;
        check_bit("out of range write raises error", error, 1'b1);

        rd_en=1; rd_addr=8'd250;
        @(negedge clk);
        rd_en=0;
        check_bit("out of range read raises error", error, 1'b1);
        check_bit("out of range read does not raise rd_valid", rd_valid, 1'b0);

        do_write(8'd20, 8'sd5);
        wr_en=1; wr_addr=8'd20; wr_data=8'sd99;
        rd_en=1; rd_addr=8'd20;
        @(negedge clk);
        wr_en=0; rd_en=0;
        check_int("read before write on same address same cycle", rd_data, 64'sd5);

        rst_n = 0;
        @(negedge clk);
        check_bit("reset clears rd_valid", rd_valid, 1'b0);
        rst_n = 1;
        @(negedge clk);
        do_read(8'd10);
        check_int("memory contents survive reset", rd_data, 64'sd42);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
