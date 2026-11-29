`timescale 1ns/1ps

// Drives two DMA channels concurrently against a shared external memory port, with channel 0 writing into a real activation_sram instance and channel 1 writing into a real weight_sram instance, to verify correctness under real arbitrated contention, channel independence on error, and reset recovery.
module dma_engine_tb;

    localparam NUM_CHANNELS = 2;
    localparam DATA_WIDTH   = 8;
    localparam ADDR_WIDTH   = 8;
    localparam MAX_ROW_LEN  = 32;
    localparam MAX_ROWS     = 8;
    localparam MAX_BURST    = 8;
    localparam ROW_LEN_BITS = $clog2(MAX_ROW_LEN + 1);
    localparam ROWS_BITS    = $clog2(MAX_ROWS + 1);
    localparam BURST_BITS   = $clog2(MAX_BURST + 1);

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n;

    reg [NUM_CHANNELS-1:0] start;
    reg [ROW_LEN_BITS-1:0] ch0_row_len, ch1_row_len;
    reg [ROWS_BITS-1:0]    ch0_row_count, ch1_row_count;
    reg [ADDR_WIDTH-1:0]   ch0_src_base, ch1_src_base, ch0_dst_base, ch1_dst_base;
    reg [ADDR_WIDTH-1:0]   ch0_src_stride, ch1_src_stride, ch0_dst_stride, ch1_dst_stride;
    reg [BURST_BITS-1:0]   ch0_burst_len, ch1_burst_len;
    reg [ADDR_WIDTH-1:0]   ch0_src_depth, ch1_src_depth, ch0_dst_depth, ch1_dst_depth;

    wire [NUM_CHANNELS-1:0] busy, done, error;
    wire [NUM_CHANNELS*3-1:0] error_code_flat;
    wire src_en;
    wire [ADDR_WIDTH-1:0] src_addr;
    reg  [DATA_WIDTH-1:0] src_rd_data;
    reg  src_rd_valid;
    wire [NUM_CHANNELS-1:0] dst_en, dst_we;
    wire [NUM_CHANNELS*ADDR_WIDTH-1:0] dst_addr_flat;
    wire [NUM_CHANNELS*DATA_WIDTH-1:0] dst_wr_data_flat;

    dma_engine #(
        .NUM_CHANNELS (NUM_CHANNELS),
        .DATA_WIDTH   (DATA_WIDTH),
        .ADDR_WIDTH   (ADDR_WIDTH),
        .MAX_ROW_LEN  (MAX_ROW_LEN),
        .MAX_ROWS     (MAX_ROWS),
        .MAX_BURST    (MAX_BURST)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .start(start),
        .row_len_flat({ch1_row_len, ch0_row_len}),
        .row_count_flat({ch1_row_count, ch0_row_count}),
        .src_base_flat({ch1_src_base, ch0_src_base}),
        .dst_base_flat({ch1_dst_base, ch0_dst_base}),
        .src_stride_flat({ch1_src_stride, ch0_src_stride}),
        .dst_stride_flat({ch1_dst_stride, ch0_dst_stride}),
        .burst_len_flat({ch1_burst_len, ch0_burst_len}),
        .src_depth_flat({ch1_src_depth, ch0_src_depth}),
        .dst_depth_flat({ch1_dst_depth, ch0_dst_depth}),
        .busy(busy), .done(done), .error(error), .error_code_flat(error_code_flat),
        .src_en(src_en), .src_addr(src_addr), .src_rd_data(src_rd_data), .src_rd_valid(src_rd_valid),
        .dst_en(dst_en), .dst_we(dst_we), .dst_addr_flat(dst_addr_flat), .dst_wr_data_flat(dst_wr_data_flat)
    );

    reg [DATA_WIDTH-1:0] ext_mem [0:255];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            src_rd_valid <= 1'b0;
            src_rd_data  <= {DATA_WIDTH{1'b0}};
        end else begin
            #1;
            src_rd_valid <= src_en;
            if (src_en) src_rd_data <= ext_mem[src_addr];
        end
    end

    wire act_rd_en = 1'b0;
    wire [ADDR_WIDTH-1:0] act_rd_addr = {ADDR_WIDTH{1'b0}};
    wire [DATA_WIDTH-1:0] act_rd_data;
    wire act_rd_valid, act_error;

    activation_sram #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .DEPTH(256)) u_act (
        .clk(clk), .rst_n(rst_n),
        .wr_en(dst_en[0] & dst_we[0]), .wr_addr(dst_addr_flat[ADDR_WIDTH-1:0]), .wr_data(dst_wr_data_flat[DATA_WIDTH-1:0]),
        .rd_en(act_rd_en), .rd_addr(act_rd_addr), .rd_data(act_rd_data), .rd_valid(act_rd_valid),
        .error(act_error)
    );

    wire wgt_rd_en = 1'b0;
    wire [ADDR_WIDTH-1:0] wgt_rd_addr = {ADDR_WIDTH{1'b0}};
    wire [DATA_WIDTH-1:0] wgt_rd_data;
    wire wgt_rd_valid, wgt_error;

    weight_sram #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .DEPTH(256)) u_wgt (
        .clk(clk), .rst_n(rst_n),
        .wr_en(dst_en[1] & dst_we[1]), .wr_addr(dst_addr_flat[2*ADDR_WIDTH-1:ADDR_WIDTH]), .wr_data(dst_wr_data_flat[2*DATA_WIDTH-1:DATA_WIDTH]),
        .rd_en(wgt_rd_en), .rd_addr(wgt_rd_addr), .rd_data(wgt_rd_data), .rd_valid(wgt_rd_valid),
        .error(wgt_error)
    );

    reg act_check_en, wgt_check_en;
    reg [ADDR_WIDTH-1:0] act_check_addr, wgt_check_addr;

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

    integer i;

    // done is a one cycle pulse per channel and the channels finish on independent cycles, so a bare wait on both done bits at once would never resolve, this task accumulates locally until every requested channel has shown done or error at least once, and reports which channels actually errored since that pulse would otherwise already be gone by the time the caller checks it
    reg [NUM_CHANNELS-1:0] last_settled_errors;

    task wait_settled(input [NUM_CHANNELS-1:0] which);
        reg [NUM_CHANNELS-1:0] seen;
        begin
            seen = {NUM_CHANNELS{1'b0}};
            last_settled_errors = {NUM_CHANNELS{1'b0}};
            while ((seen & which) != which) begin
                @(negedge clk);
                seen = seen | done | error;
                last_settled_errors = last_settled_errors | error;
            end
        end
    endtask

    task read_act(input [ADDR_WIDTH-1:0] addr, output [DATA_WIDTH-1:0] data);
        begin
            force act_rd_en = 1'b1;
            force act_rd_addr = addr;
            @(negedge clk);
            release act_rd_en;
            release act_rd_addr;
            data = act_rd_data;
        end
    endtask

    task read_wgt(input [ADDR_WIDTH-1:0] addr, output [DATA_WIDTH-1:0] data);
        begin
            force wgt_rd_en = 1'b1;
            force wgt_rd_addr = addr;
            @(negedge clk);
            release wgt_rd_en;
            release wgt_rd_addr;
            data = wgt_rd_data;
        end
    endtask

    reg [DATA_WIDTH-1:0] readback;

    initial begin
        errors = 0;
        rst_n = 0; start = 0;
        ch0_row_len=0; ch1_row_len=0; ch0_row_count=0; ch1_row_count=0;
        ch0_src_base=0; ch1_src_base=0; ch0_dst_base=0; ch1_dst_base=0;
        ch0_src_stride=0; ch1_src_stride=0; ch0_dst_stride=0; ch1_dst_stride=0;
        ch0_burst_len=0; ch1_burst_len=0;
        ch0_src_depth=0; ch1_src_depth=0; ch0_dst_depth=0; ch1_dst_depth=0;
        for (i = 0; i < 256; i = i + 1) ext_mem[i] = i[7:0] + 8'd1;
        @(negedge clk); rst_n = 1; @(negedge clk);

        // both channels transfer concurrently from disjoint source regions into their own destination memory
        ch0_src_base = 0;  ch0_dst_base = 0;  ch0_row_len = 20; ch0_row_count = 1; ch0_burst_len = 4;
        ch0_src_stride = 0; ch0_dst_stride = 0; ch0_src_depth = 200; ch0_dst_depth = 200;
        ch1_src_base = 100; ch1_dst_base = 0; ch1_row_len = 20; ch1_row_count = 1; ch1_burst_len = 3;
        ch1_src_stride = 0; ch1_dst_stride = 0; ch1_src_depth = 200; ch1_dst_depth = 200;
        start = 2'b11;
        @(negedge clk);
        start = 2'b00;
        wait_settled(2'b11);
        @(negedge clk);
        check_bit("concurrent transfer: channel 0 no error", error[0], 1'b0);
        check_bit("concurrent transfer: channel 1 no error", error[1], 1'b0);
        read_act(0, readback);  check_int("concurrent transfer: activation[0]",  readback, ext_mem[0]);
        read_act(19, readback); check_int("concurrent transfer: activation[19]", readback, ext_mem[19]);
        read_wgt(0, readback);  check_int("concurrent transfer: weight[0]",  readback, ext_mem[100]);
        read_wgt(19, readback); check_int("concurrent transfer: weight[19]", readback, ext_mem[119]);

        // channel 0 does a strided 2x2 transfer while channel 1 runs a plain linear transfer, concurrently
        ch0_src_base = 30; ch0_dst_base = 50; ch0_row_len = 2; ch0_row_count = 2; ch0_burst_len = 2;
        ch0_src_stride = 4; ch0_dst_stride = 2; ch0_src_depth = 200; ch0_dst_depth = 200;
        ch1_src_base = 60; ch1_dst_base = 60; ch1_row_len = 5; ch1_row_count = 1; ch1_burst_len = 5;
        ch1_src_stride = 0; ch1_dst_stride = 0; ch1_src_depth = 200; ch1_dst_depth = 200;
        start = 2'b11;
        @(negedge clk);
        start = 2'b00;
        wait_settled(2'b11);
        @(negedge clk);
        check_bit("strided plus linear: channel 0 no error", error[0], 1'b0);
        check_bit("strided plus linear: channel 1 no error", error[1], 1'b0);
        read_act(50, readback); check_int("strided: row0 col0", readback, ext_mem[30]);
        read_act(51, readback); check_int("strided: row0 col1", readback, ext_mem[31]);
        read_act(52, readback); check_int("strided: row1 col0", readback, ext_mem[34]);
        read_act(53, readback); check_int("strided: row1 col1", readback, ext_mem[35]);
        read_wgt(60, readback); check_int("concurrent linear on channel 1: weight[60]", readback, ext_mem[60]);
        read_wgt(64, readback); check_int("concurrent linear on channel 1: weight[64]", readback, ext_mem[64]);

        // channel 0 is misconfigured to exceed its destination depth while channel 1 runs a normal transfer, channels must stay independent
        ch0_src_base = 0; ch0_dst_base = 0; ch0_row_len = 10; ch0_row_count = 1; ch0_burst_len = 4;
        ch0_src_stride = 0; ch0_dst_stride = 0; ch0_src_depth = 200; ch0_dst_depth = 5;
        ch1_src_base = 70; ch1_dst_base = 80; ch1_row_len = 4; ch1_row_count = 1; ch1_burst_len = 4;
        ch1_src_stride = 0; ch1_dst_stride = 0; ch1_src_depth = 200; ch1_dst_depth = 200;
        start = 2'b11;
        @(negedge clk);
        start = 2'b00;
        wait_settled(2'b11);
        @(negedge clk);
        check_bit("misconfigured channel 0 raises its own error", last_settled_errors[0], 1'b1);
        check_int("misconfigured channel 0 error code", error_code_flat[2:0], 32'd2);
        check_bit("channel 1 is unaffected by channel 0's error", last_settled_errors[1], 1'b0);
        read_wgt(80, readback); check_int("channel 1 still completed correctly", readback, ext_mem[70]);

        // reset mid transfer on both channels, then verify both recover
        ch0_src_base = 0; ch0_dst_base = 0; ch0_row_len = 8; ch0_row_count = 1; ch0_burst_len = 4;
        ch0_src_stride = 0; ch0_dst_stride = 0; ch0_src_depth = 200; ch0_dst_depth = 200;
        ch1_src_base = 0; ch1_dst_base = 0; ch1_row_len = 8; ch1_row_count = 1; ch1_burst_len = 4;
        ch1_src_stride = 0; ch1_dst_stride = 0; ch1_src_depth = 200; ch1_dst_depth = 200;
        start = 2'b11;
        @(negedge clk);
        start = 2'b00;
        repeat (2) @(negedge clk);
        check_bit("reset mid transfer: both channels busy beforehand", &busy, 1'b1);
        rst_n = 0;
        @(negedge clk);
        check_bit("reset mid transfer: both channels cleared", |busy, 1'b0);
        rst_n = 1;
        @(negedge clk);
        ch0_src_base = 0; ch0_dst_base = 100; ch0_row_len = 4; ch0_row_count = 1; ch0_burst_len = 4;
        ch0_src_stride = 0; ch0_dst_stride = 0; ch0_src_depth = 200; ch0_dst_depth = 200;
        start = 2'b01;
        @(negedge clk);
        start = 2'b00;
        wait_settled(2'b01);
        @(negedge clk);
        check_bit("valid transfer after reset succeeds", error[0], 1'b0);
        read_act(100, readback); check_int("valid transfer after reset: activation[100]", readback, ext_mem[0]);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
