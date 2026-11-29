`timescale 1ns/1ps

// Checks activation_sram read and write timing, address validation, reset behavior, and parameterization at three widths and depths.
module activation_sram_tb;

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

    reg rst_n_a;
    reg wr_en_a; reg [7:0] wr_addr_a; reg signed [7:0] wr_data_a;
    reg rd_en_a; reg [7:0] rd_addr_a;
    wire signed [7:0] rd_data_a;
    wire rd_valid_a, error_a;

    activation_sram #(.DATA_WIDTH(8), .ADDR_WIDTH(8), .DEPTH(256)) dut_a (
        .clk(clk), .rst_n(rst_n_a),
        .wr_en(wr_en_a), .wr_addr(wr_addr_a), .wr_data(wr_data_a),
        .rd_en(rd_en_a), .rd_addr(rd_addr_a), .rd_data(rd_data_a), .rd_valid(rd_valid_a),
        .error(error_a));

    task a_write(input [7:0] addr, input signed [7:0] data);
        begin wr_en_a=1; wr_addr_a=addr; wr_data_a=data; @(negedge clk); wr_en_a=0; end
    endtask
    task a_read(input [7:0] addr);
        begin rd_en_a=1; rd_addr_a=addr; @(negedge clk); rd_en_a=0; end
    endtask

    reg rst_n_b;
    reg wr_en_b; reg [6:0] wr_addr_b; reg signed [15:0] wr_data_b;
    reg rd_en_b; reg [6:0] rd_addr_b;
    wire signed [15:0] rd_data_b;
    wire rd_valid_b, error_b;

    activation_sram #(.DATA_WIDTH(16), .ADDR_WIDTH(7), .DEPTH(64)) dut_b (
        .clk(clk), .rst_n(rst_n_b),
        .wr_en(wr_en_b), .wr_addr(wr_addr_b), .wr_data(wr_data_b),
        .rd_en(rd_en_b), .rd_addr(rd_addr_b), .rd_data(rd_data_b), .rd_valid(rd_valid_b),
        .error(error_b));

    task b_write(input [6:0] addr, input signed [15:0] data);
        begin wr_en_b=1; wr_addr_b=addr; wr_data_b=data; @(negedge clk); wr_en_b=0; end
    endtask
    task b_read(input [6:0] addr);
        begin rd_en_b=1; rd_addr_b=addr; @(negedge clk); rd_en_b=0; end
    endtask

    reg rst_n_c;
    reg wr_en_c; reg [3:0] wr_addr_c; reg signed [31:0] wr_data_c;
    reg rd_en_c; reg [3:0] rd_addr_c;
    wire signed [31:0] rd_data_c;
    wire rd_valid_c, error_c;

    activation_sram #(.DATA_WIDTH(32), .ADDR_WIDTH(4), .DEPTH(16)) dut_c (
        .clk(clk), .rst_n(rst_n_c),
        .wr_en(wr_en_c), .wr_addr(wr_addr_c), .wr_data(wr_data_c),
        .rd_en(rd_en_c), .rd_addr(rd_addr_c), .rd_data(rd_data_c), .rd_valid(rd_valid_c),
        .error(error_c));

    task c_write(input [3:0] addr, input signed [31:0] data);
        begin wr_en_c=1; wr_addr_c=addr; wr_data_c=data; @(negedge clk); wr_en_c=0; end
    endtask
    task c_read(input [3:0] addr);
        begin rd_en_c=1; rd_addr_c=addr; @(negedge clk); rd_en_c=0; end
    endtask

    initial begin
        errors = 0;

        rst_n_a=0; wr_en_a=0; wr_addr_a=0; wr_data_a=0; rd_en_a=0; rd_addr_a=0;
        @(negedge clk);
        check_bit("dut_a reset rd_valid", rd_valid_a, 1'b0);
        check_bit("dut_a reset error", error_a, 1'b0);
        check_int("dut_a reset rd_data", rd_data_a, 64'sd0);
        rst_n_a=1;

        a_write(8'd10, 8'sd42);
        a_read(8'd10);
        check_int("write one location read back", rd_data_a, 64'sd42);
        check_bit("rd_valid after legitimate read", rd_valid_a, 1'b1);

        a_write(8'd0, 8'sd1);
        a_write(8'd1, 8'sd2);
        a_write(8'd2, 8'sd3);
        a_read(8'd0); check_int("multi location C0", rd_data_a, 64'sd1);
        a_read(8'd1); check_int("multi location C1", rd_data_a, 64'sd2);
        a_read(8'd2); check_int("multi location C2", rd_data_a, 64'sd3);

        a_write(8'd20, 8'sd127);  a_read(8'd20); check_int("signed pattern 127", rd_data_a, 64'sd127);
        a_write(8'd21, -8'sd128); a_read(8'd21); check_int("signed pattern minus 128", rd_data_a, -64'sd128);
        a_write(8'd22, -8'sd1);   a_read(8'd22); check_int("signed pattern minus 1", rd_data_a, -64'sd1);
        a_write(8'd23, 8'sd0);    a_read(8'd23); check_int("signed pattern 0", rd_data_a, 64'sd0);
        a_write(8'd24, 8'sd1);    a_read(8'd24); check_int("signed pattern 1", rd_data_a, 64'sd1);

        a_write(8'd30, 8'sd11);
        a_write(8'd31, 8'sd22);
        a_write(8'd32, 8'sd33);
        rd_en_a=1; rd_addr_a=8'd30; @(negedge clk);
        rd_addr_a=8'd31;
        check_int("consecutive read first result", rd_data_a, 64'sd11);
        @(negedge clk);
        rd_addr_a=8'd32;
        check_int("consecutive read second result", rd_data_a, 64'sd22);
        @(negedge clk);
        rd_en_a=0;
        check_int("consecutive read third result", rd_data_a, 64'sd33);
        @(negedge clk);
        check_bit("rd_valid drops one cycle after rd_en deasserted", rd_valid_a, 1'b0);

        a_write(8'd40, 8'sd55);
        a_read(8'd40);
        check_int("value before disabled read", rd_data_a, 64'sd55);
        rd_en_a = 0;
        @(negedge clk);
        check_int("rd_data holds previous value when rd_en deasserted", rd_data_a, 64'sd55);
        check_bit("rd_valid is 0 when rd_en was deasserted", rd_valid_a, 1'b0);

        a_write(8'd50, 8'sd5);
        wr_en_a=1; wr_addr_a=8'd50; wr_data_a=8'sd99;
        rd_en_a=1; rd_addr_a=8'd50;
        @(negedge clk);
        wr_en_a=0; rd_en_a=0;
        check_int("read before write on same address same cycle", rd_data_a, 64'sd5);
        a_read(8'd50);
        check_int("write committed for the following read", rd_data_a, 64'sd99);

        a_write(8'd60, 8'sd7);
        wr_en_a=0; wr_addr_a=8'd60; wr_data_a=8'sd123;
        @(negedge clk);
        a_read(8'd60);
        check_int("disabled write does not modify memory", rd_data_a, 64'sd7);

        a_write(8'd70, 8'sd9);
        wr_en_a=1; wr_addr_a=8'd71; wr_data_a=8'sd88;
        rd_en_a=1; rd_addr_a=8'd70;
        @(negedge clk);
        wr_en_a=0; rd_en_a=0;
        check_int("simultaneous read and write to different addresses", rd_data_a, 64'sd9);
        a_read(8'd71);
        check_int("the simultaneous write took effect", rd_data_a, 64'sd88);

        a_write(8'd0, -8'sd5);
        a_read(8'd0);
        check_int("address zero", rd_data_a, -64'sd5);
        a_write(8'd255, 8'sd17);
        a_read(8'd255);
        check_int("final valid address", rd_data_a, 64'sd17);

        rst_n_a = 0;
        @(negedge clk);
        check_bit("reset during access clears rd_valid", rd_valid_a, 1'b0);
        rst_n_a = 1;
        @(negedge clk);
        a_read(8'd10);
        check_int("memory contents survive reset", rd_data_a, 64'sd42);

        rst_n_b=0; wr_en_b=0; wr_addr_b=0; wr_data_b=0; rd_en_b=0; rd_addr_b=0;
        @(negedge clk); rst_n_b=1;

        b_write(7'd0, 16'sd1234);
        b_read(7'd0);
        check_int("dut_b write and read back", rd_data_b, 64'sd1234);

        b_write(7'd63, -16'sd4321);
        b_read(7'd63);
        check_int("dut_b final valid address", rd_data_b, -64'sd4321);

        wr_en_b=1; wr_addr_b=7'd100; wr_data_b=16'sd999;
        @(negedge clk);
        wr_en_b=0;
        check_bit("dut_b invalid write address raises error", error_b, 1'b1);

        rd_en_b=1; rd_addr_b=7'd100;
        @(negedge clk);
        rd_en_b=0;
        check_bit("dut_b invalid read address raises error", error_b, 1'b1);
        check_bit("dut_b invalid read does not raise rd_valid", rd_valid_b, 1'b0);
        check_int("dut_b invalid read does not disturb rd_data", rd_data_b, -64'sd4321);

        b_write(7'd5, 16'sd555);
        wr_en_b=1; wr_addr_b=7'd120; wr_data_b=16'sd777;
        @(negedge clk);
        wr_en_b=0;
        b_read(7'd5);
        check_int("rejected out of range write does not corrupt a valid location", rd_data_b, 64'sd555);

        rst_n_c=0; wr_en_c=0; wr_addr_c=0; wr_data_c=0; rd_en_c=0; rd_addr_c=0;
        @(negedge clk); rst_n_c=1;

        c_write(4'd0, 32'sd70000);
        c_read(4'd0);
        check_int("dut_c write and read back", rd_data_c, 64'sd70000);
        c_write(4'd15, -32'sd70000);
        c_read(4'd15);
        check_int("dut_c final valid address", rd_data_c, -64'sd70000);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
