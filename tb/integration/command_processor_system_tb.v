`timescale 1ns/1ps

// Drives the canonical LOAD_ACTIVATIONS, LOAD_WEIGHTS, CONFIGURE_GEMM, EXECUTE_GEMM, STORE_OUTPUT pipeline through command_processor.v against three real dma_channel instances and a real gemm_controller instance, proving the two loads genuinely run concurrently, execute genuinely waits for both, and the whole schedule produces correct results end to end. gemm_controller's own host interface is row and column indexed, not a flat address, so it is fed through its native write and read ports rather than through a DMA port, a flat address adapter for that interface is reasonable follow on work, not part of this generation.
module command_processor_system_tb;

    localparam CMD_SLOTS   = 4;
    localparam ADDR_WIDTH  = 8;
    localparam MAX_ROW_LEN = 64;
    localparam MAX_ROWS    = 8;
    localparam MAX_BURST   = 8;
    localparam DIM_BITS    = 16;
    localparam ROW_LEN_BITS = $clog2(MAX_ROW_LEN+1);
    localparam ROWS_BITS    = $clog2(MAX_ROWS+1);
    localparam BURST_BITS   = $clog2(MAX_BURST+1);
    localparam TAG_BITS     = $clog2(CMD_SLOTS);

    localparam OP_NOP               = 3'd0;
    localparam OP_LOAD_ACTIVATIONS  = 3'd1;
    localparam OP_LOAD_WEIGHTS      = 3'd2;
    localparam OP_CONFIGURE_GEMM    = 3'd3;
    localparam OP_EXECUTE_GEMM      = 3'd4;
    localparam OP_STORE_OUTPUT      = 3'd5;

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n;

    reg  push_valid;
    wire push_ready;
    reg  [2:0] push_opcode;
    reg  [CMD_SLOTS-1:0] push_depends_mask;
    reg  [ROW_LEN_BITS-1:0] push_row_len;
    reg  [ROWS_BITS-1:0] push_row_count;
    reg  [ADDR_WIDTH-1:0] push_src_base, push_dst_base, push_src_stride, push_dst_stride;
    reg  [BURST_BITS-1:0] push_burst_len;
    reg  [ADDR_WIDTH-1:0] push_src_depth, push_dst_depth;
    reg  [DIM_BITS-1:0] push_matrix_m, push_matrix_n, push_matrix_k;
    wire [TAG_BITS-1:0] push_tag;

    wire idle;
    wire [CMD_SLOTS-1:0] done_mask;
    wire error;
    wire [TAG_BITS-1:0] error_tag;

    wire dma0_start, dma1_start, dma2_start;
    wire [ROW_LEN_BITS-1:0] dma0_row_len, dma1_row_len, dma2_row_len;
    wire [ROWS_BITS-1:0] dma0_row_count, dma1_row_count, dma2_row_count;
    wire [ADDR_WIDTH-1:0] dma0_src_base, dma1_src_base, dma2_src_base;
    wire [ADDR_WIDTH-1:0] dma0_dst_base, dma1_dst_base, dma2_dst_base;
    wire [ADDR_WIDTH-1:0] dma0_src_stride, dma1_src_stride, dma2_src_stride;
    wire [ADDR_WIDTH-1:0] dma0_dst_stride, dma1_dst_stride, dma2_dst_stride;
    wire [BURST_BITS-1:0] dma0_burst_len, dma1_burst_len, dma2_burst_len;
    wire [ADDR_WIDTH-1:0] dma0_src_depth, dma1_src_depth, dma2_src_depth;
    wire [ADDR_WIDTH-1:0] dma0_dst_depth, dma1_dst_depth, dma2_dst_depth;
    wire dma0_busy, dma0_done, dma0_error;
    wire dma1_busy, dma1_done, dma1_error;
    wire dma2_busy, dma2_done, dma2_error;

    wire gemm_start;
    wire [DIM_BITS-1:0] gemm_matrix_m, gemm_matrix_n, gemm_matrix_k;
    wire gemm_busy, gemm_done, gemm_error;

    command_processor #(
        .CMD_SLOTS(CMD_SLOTS), .ADDR_WIDTH(ADDR_WIDTH),
        .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST), .DIM_BITS(DIM_BITS)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .push_valid(push_valid), .push_ready(push_ready), .push_opcode(push_opcode),
        .push_depends_mask(push_depends_mask), .push_row_len(push_row_len), .push_row_count(push_row_count),
        .push_src_base(push_src_base), .push_dst_base(push_dst_base),
        .push_src_stride(push_src_stride), .push_dst_stride(push_dst_stride),
        .push_burst_len(push_burst_len), .push_src_depth(push_src_depth), .push_dst_depth(push_dst_depth),
        .push_matrix_m(push_matrix_m), .push_matrix_n(push_matrix_n), .push_matrix_k(push_matrix_k),
        .push_tag(push_tag),
        .idle(idle), .done_mask(done_mask), .error(error), .error_tag(error_tag),
        .dma0_start(dma0_start), .dma0_row_len(dma0_row_len), .dma0_row_count(dma0_row_count),
        .dma0_src_base(dma0_src_base), .dma0_dst_base(dma0_dst_base),
        .dma0_src_stride(dma0_src_stride), .dma0_dst_stride(dma0_dst_stride),
        .dma0_burst_len(dma0_burst_len), .dma0_src_depth(dma0_src_depth), .dma0_dst_depth(dma0_dst_depth),
        .dma0_busy(dma0_busy), .dma0_done(dma0_done), .dma0_error(dma0_error),
        .dma1_start(dma1_start), .dma1_row_len(dma1_row_len), .dma1_row_count(dma1_row_count),
        .dma1_src_base(dma1_src_base), .dma1_dst_base(dma1_dst_base),
        .dma1_src_stride(dma1_src_stride), .dma1_dst_stride(dma1_dst_stride),
        .dma1_burst_len(dma1_burst_len), .dma1_src_depth(dma1_src_depth), .dma1_dst_depth(dma1_dst_depth),
        .dma1_busy(dma1_busy), .dma1_done(dma1_done), .dma1_error(dma1_error),
        .dma2_start(dma2_start), .dma2_row_len(dma2_row_len), .dma2_row_count(dma2_row_count),
        .dma2_src_base(dma2_src_base), .dma2_dst_base(dma2_dst_base),
        .dma2_src_stride(dma2_src_stride), .dma2_dst_stride(dma2_dst_stride),
        .dma2_burst_len(dma2_burst_len), .dma2_src_depth(dma2_src_depth), .dma2_dst_depth(dma2_dst_depth),
        .dma2_busy(dma2_busy), .dma2_done(dma2_done), .dma2_error(dma2_error),
        .gemm_start(gemm_start), .gemm_matrix_m(gemm_matrix_m), .gemm_matrix_n(gemm_matrix_n), .gemm_matrix_k(gemm_matrix_k),
        .gemm_busy(gemm_busy), .gemm_done(gemm_done), .gemm_error(gemm_error)
    );

    reg [7:0] ext_mem [0:255];

    wire act_wr_en; wire [ADDR_WIDTH-1:0] act_wr_addr; wire [7:0] act_wr_data;
    wire act_rd_valid; wire [7:0] act_rd_data; wire act_error;
    reg act_rd_en; reg [ADDR_WIDTH-1:0] act_rd_addr;

    wire dma0_src_en; wire [ADDR_WIDTH-1:0] dma0_src_addr_w;
    reg dma0_rd_valid_r;
    reg [7:0] dma0_rd_data_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin dma0_rd_valid_r <= 1'b0; dma0_rd_data_r <= 8'd0; end
        else begin
            #1;
            dma0_rd_valid_r <= dma0_src_en;
            if (dma0_src_en) dma0_rd_data_r <= ext_mem[dma0_src_addr_w];
        end
    end

    dma_channel #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST)) u_dma0 (
        .clk(clk), .rst_n(rst_n),
        .start(dma0_start), .row_len(dma0_row_len), .row_count(dma0_row_count),
        .src_base(dma0_src_base), .dst_base(dma0_dst_base),
        .src_stride(dma0_src_stride), .dst_stride(dma0_dst_stride),
        .burst_len(dma0_burst_len), .src_depth(dma0_src_depth), .dst_depth(dma0_dst_depth),
        .busy(dma0_busy), .done(dma0_done), .error(dma0_error), .error_code(),
        .bus_req(), .bus_gnt(1'b1),
        .src_en(dma0_src_en), .src_addr(dma0_src_addr_w), .src_rd_data(dma0_rd_data_r), .src_rd_valid(dma0_rd_valid_r),
        .dst_en(act_wr_en), .dst_we(), .dst_addr(act_wr_addr), .dst_wr_data(act_wr_data)
    );

    activation_sram #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .DEPTH(256)) u_act_sram (
        .clk(clk), .rst_n(rst_n),
        .wr_en(act_wr_en), .wr_addr(act_wr_addr), .wr_data(act_wr_data),
        .rd_en(act_rd_en), .rd_addr(act_rd_addr), .rd_data(act_rd_data), .rd_valid(act_rd_valid),
        .error(act_error)
    );

    wire wgt_wr_en; wire [ADDR_WIDTH-1:0] wgt_wr_addr; wire [7:0] wgt_wr_data;
    wire wgt_rd_valid; wire [7:0] wgt_rd_data; wire wgt_error;
    reg wgt_rd_en; reg [ADDR_WIDTH-1:0] wgt_rd_addr;

    wire dma1_src_en; wire [ADDR_WIDTH-1:0] dma1_src_addr_w;
    reg dma1_rd_valid_r;
    reg [7:0] dma1_rd_data_r;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin dma1_rd_valid_r <= 1'b0; dma1_rd_data_r <= 8'd0; end
        else begin
            #1;
            dma1_rd_valid_r <= dma1_src_en;
            if (dma1_src_en) dma1_rd_data_r <= ext_mem[dma1_src_addr_w];
        end
    end

    dma_channel #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST)) u_dma1 (
        .clk(clk), .rst_n(rst_n),
        .start(dma1_start), .row_len(dma1_row_len), .row_count(dma1_row_count),
        .src_base(dma1_src_base), .dst_base(dma1_dst_base),
        .src_stride(dma1_src_stride), .dst_stride(dma1_dst_stride),
        .burst_len(dma1_burst_len), .src_depth(dma1_src_depth), .dst_depth(dma1_dst_depth),
        .busy(dma1_busy), .done(dma1_done), .error(dma1_error), .error_code(),
        .bus_req(), .bus_gnt(1'b1),
        .src_en(dma1_src_en), .src_addr(dma1_src_addr_w), .src_rd_data(dma1_rd_data_r), .src_rd_valid(dma1_rd_valid_r),
        .dst_en(wgt_wr_en), .dst_we(), .dst_addr(wgt_wr_addr), .dst_wr_data(wgt_wr_data)
    );

    weight_sram #(.DATA_WIDTH(8), .ADDR_WIDTH(ADDR_WIDTH), .DEPTH(256)) u_wgt_sram (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wgt_wr_en), .wr_addr(wgt_wr_addr), .wr_data(wgt_wr_data),
        .rd_en(wgt_rd_en), .rd_addr(wgt_rd_addr), .rd_data(wgt_rd_data), .rd_valid(wgt_rd_valid),
        .error(wgt_error)
    );

    wire out_rd_en_dma; wire [ADDR_WIDTH-1:0] out_rd_addr_dma;
    wire [31:0] out_rd_data_dma; wire out_rd_valid_dma;
    reg out_wr_en; reg [ADDR_WIDTH-1:0] out_wr_addr; reg signed [31:0] out_wr_data;
    wire out_error;
    wire dma2_dst_en, dma2_dst_we; wire [ADDR_WIDTH-1:0] dma2_dst_addr_w; wire [31:0] dma2_dst_wr_data_w;
    reg [31:0] ext_output_mem [0:255];

    always @(posedge clk) begin
        #1;
        if (dma2_dst_en && dma2_dst_we) ext_output_mem[dma2_dst_addr_w] <= dma2_dst_wr_data_w;
    end

    dma_channel #(.DATA_WIDTH(32), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST)) u_dma2 (
        .clk(clk), .rst_n(rst_n),
        .start(dma2_start), .row_len(dma2_row_len), .row_count(dma2_row_count),
        .src_base(dma2_src_base), .dst_base(dma2_dst_base),
        .src_stride(dma2_src_stride), .dst_stride(dma2_dst_stride),
        .burst_len(dma2_burst_len), .src_depth(dma2_src_depth), .dst_depth(dma2_dst_depth),
        .busy(dma2_busy), .done(dma2_done), .error(dma2_error), .error_code(),
        .bus_req(), .bus_gnt(1'b1),
        .src_en(out_rd_en_dma), .src_addr(out_rd_addr_dma), .src_rd_data(out_rd_data_dma), .src_rd_valid(out_rd_valid_dma),
        .dst_en(dma2_dst_en), .dst_we(dma2_dst_we), .dst_addr(dma2_dst_addr_w), .dst_wr_data(dma2_dst_wr_data_w)
    );

    output_sram #(.DATA_WIDTH(32), .ADDR_WIDTH(ADDR_WIDTH), .DEPTH(256)) u_out_sram (
        .clk(clk), .rst_n(rst_n),
        .wr_en(out_wr_en), .wr_addr(out_wr_addr), .wr_data(out_wr_data),
        .rd_en(out_rd_en_dma), .rd_addr(out_rd_addr_dma), .rd_data(out_rd_data_dma), .rd_valid(out_rd_valid_dma),
        .error(out_error)
    );

    reg gemm_a_wr_en, gemm_b_wr_en;
    reg [3:0] gemm_a_wr_row, gemm_b_wr_col;
    reg [4:0] gemm_a_wr_k, gemm_b_wr_k;
    reg signed [7:0] gemm_a_wr_data, gemm_b_wr_data;
    wire gemm_busy_ignored;
    reg [3:0] gemm_c_rd_row, gemm_c_rd_col;
    reg gemm_c_rd_en;
    wire signed [31:0] gemm_c_rd_data;
    wire gemm_c_rd_valid;
    reg gemm_ext_act_en, gemm_ext_act_we, gemm_ext_wgt_en, gemm_ext_wgt_we;
    reg [8:0] gemm_ext_act_addr, gemm_ext_wgt_addr;
    reg signed [7:0] gemm_ext_act_wr_data, gemm_ext_wgt_wr_data;

    gemm_controller dut_gemm (
        .clk(clk), .rst_n(rst_n), .start(gemm_start),
        .matrix_m(gemm_matrix_m), .matrix_n(gemm_matrix_n), .matrix_k(gemm_matrix_k),
        .a_wr_en(gemm_a_wr_en), .a_wr_row(gemm_a_wr_row), .a_wr_k(gemm_a_wr_k), .a_wr_data(gemm_a_wr_data),
        .b_wr_en(gemm_b_wr_en), .b_wr_k(gemm_b_wr_k), .b_wr_col(gemm_b_wr_col), .b_wr_data(gemm_b_wr_data),
        .busy(gemm_busy), .done(gemm_done), .error(gemm_error), .error_code(),
        .c_rd_row(gemm_c_rd_row), .c_rd_col(gemm_c_rd_col), .c_rd_en(gemm_c_rd_en),
        .c_rd_data(gemm_c_rd_data), .c_rd_valid(gemm_c_rd_valid),
        .ext_act_req_en(gemm_ext_act_en), .ext_act_req_we(gemm_ext_act_we), .ext_act_req_addr(gemm_ext_act_addr),
        .ext_act_req_wr_data(gemm_ext_act_wr_data), .ext_act_rd_data(), .ext_act_rd_valid(), .ext_act_stall(),
        .ext_wgt_req_en(gemm_ext_wgt_en), .ext_wgt_req_we(gemm_ext_wgt_we), .ext_wgt_req_addr(gemm_ext_wgt_addr),
        .ext_wgt_req_wr_data(gemm_ext_wgt_wr_data), .ext_wgt_rd_data(), .ext_wgt_rd_valid(), .ext_wgt_stall()
    );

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

    task do_push(
        input [2:0] opcode, input [CMD_SLOTS-1:0] depends,
        input [ADDR_WIDTH-1:0] src_base, input [ADDR_WIDTH-1:0] dst_base,
        input [ROW_LEN_BITS-1:0] row_len,
        input [DIM_BITS-1:0] mm, input [DIM_BITS-1:0] mn, input [DIM_BITS-1:0] mk,
        output [TAG_BITS-1:0] tag
    );
        begin
            push_valid = 1'b1;
            push_opcode = opcode;
            push_depends_mask = depends;
            push_src_base = src_base;
            push_dst_base = dst_base;
            push_src_stride = {ADDR_WIDTH{1'b0}};
            push_dst_stride = {ADDR_WIDTH{1'b0}};
            push_row_len = row_len;
            push_row_count = 1;
            push_burst_len = 4;
            push_src_depth = 8'd200;
            push_dst_depth = 8'd200;
            push_matrix_m = mm;
            push_matrix_n = mn;
            push_matrix_k = mk;
            tag = push_tag;
            @(negedge clk);
            push_valid = 1'b0;
        end
    endtask

    task load_a(input [3:0] row, input [4:0] k, input signed [7:0] d);
        begin gemm_a_wr_en=1; gemm_a_wr_row=row; gemm_a_wr_k=k; gemm_a_wr_data=d; @(negedge clk); gemm_a_wr_en=0; end
    endtask
    task load_b(input [4:0] k, input [3:0] col, input signed [7:0] d);
        begin gemm_b_wr_en=1; gemm_b_wr_k=k; gemm_b_wr_col=col; gemm_b_wr_data=d; @(negedge clk); gemm_b_wr_en=0; end
    endtask

    reg [TAG_BITS-1:0] t_act, t_wgt, t_cfg, t_exec, t_store;
    integer i;

    initial begin
        errors = 0;
        rst_n = 0;
        push_valid = 0; push_opcode = OP_NOP; push_depends_mask = 0;
        push_row_len = 0; push_row_count = 0; push_src_base = 0; push_dst_base = 0;
        push_src_stride = 0; push_dst_stride = 0; push_burst_len = 0; push_src_depth = 0; push_dst_depth = 0;
        push_matrix_m = 0; push_matrix_n = 0; push_matrix_k = 0;
        act_rd_en = 0; act_rd_addr = 0; wgt_rd_en = 0; wgt_rd_addr = 0;
        out_wr_en = 0; out_wr_addr = 0; out_wr_data = 0;
        gemm_a_wr_en = 0; gemm_b_wr_en = 0; gemm_c_rd_en = 0; gemm_c_rd_row = 0; gemm_c_rd_col = 0;
        gemm_ext_act_en = 0; gemm_ext_act_we = 0; gemm_ext_act_addr = 0; gemm_ext_act_wr_data = 0;
        gemm_ext_wgt_en = 0; gemm_ext_wgt_we = 0; gemm_ext_wgt_addr = 0; gemm_ext_wgt_wr_data = 0;
        for (i = 0; i < 256; i = i + 1) ext_mem[i] = i[7:0] + 8'd1;
        @(negedge clk); rst_n = 1; @(negedge clk);

        out_wr_en = 1'b1;
        for (i = 0; i < 4; i = i + 1) begin
            out_wr_addr = i[ADDR_WIDTH-1:0];
            out_wr_data = 32'sd900 + i;
            @(negedge clk);
        end
        out_wr_en = 1'b0;

        load_a(0, 0, 8'sd2); load_a(0, 1, 8'sd3);
        load_a(1, 0, 8'sd4); load_a(1, 1, 8'sd5);
        load_b(0, 0, 8'sd6); load_b(0, 1, 8'sd7);
        load_b(1, 0, 8'sd8); load_b(1, 1, 8'sd9);

        do_push(OP_LOAD_ACTIVATIONS, {CMD_SLOTS{1'b0}}, 8'd0, 8'd0, 4, 0, 0, 0, t_act);
        do_push(OP_LOAD_WEIGHTS, {CMD_SLOTS{1'b0}}, 8'd50, 8'd0, 4, 0, 0, 0, t_wgt);
        @(negedge clk);
        check_bit("the two loads run concurrently on their own dma channels", (dma0_busy && dma1_busy), 1'b1);

        // configure gemm completes instantly and is synchronously finished by program order before this next push even happens, so execute only needs a real dependency on the two multi cycle loads, depending on configure's own tag would self reference once that tag is recycled
        do_push(OP_CONFIGURE_GEMM, {CMD_SLOTS{1'b0}}, 8'd0, 8'd0, 0, 16'd2, 16'd2, 16'd2, t_cfg);
        @(negedge clk);
        do_push(OP_EXECUTE_GEMM, ((1 << t_act) | (1 << t_wgt)), 8'd0, 8'd0, 0, 0, 0, 0, t_exec);
        repeat (2) @(negedge clk);
        check_bit("execute gemm waits for both loads", gemm_busy, 1'b0);

        while (!gemm_busy) @(negedge clk);
        check_bit("execute gemm starts once every dependency is satisfied", gemm_busy, 1'b1);

        while (!done_mask[t_exec]) @(negedge clk);
        @(negedge clk);

        check_bit("no error anywhere in the pipeline", error, 1'b0);

        act_rd_en = 1'b1; act_rd_addr = 8'd0; @(negedge clk); act_rd_en = 1'b0;
        check_int("activation sram loaded correctly by dma channel 0", act_rd_data, ext_mem[0]);
        act_rd_en = 1'b1; act_rd_addr = 8'd3; @(negedge clk); act_rd_en = 1'b0;
        check_int("activation sram loaded correctly at the last element", act_rd_data, ext_mem[3]);

        wgt_rd_en = 1'b1; wgt_rd_addr = 8'd0; @(negedge clk); wgt_rd_en = 1'b0;
        check_int("weight sram loaded correctly by dma channel 1", wgt_rd_data, ext_mem[50]);

        gemm_c_rd_row = 0; gemm_c_rd_col = 0; gemm_c_rd_en = 1'b1; @(negedge clk); gemm_c_rd_en = 1'b0;
        check_int("gemm controller computed the correct result C[0][0]", gemm_c_rd_data, 32'sd36);
        gemm_c_rd_row = 1; gemm_c_rd_col = 1; gemm_c_rd_en = 1'b1; @(negedge clk); gemm_c_rd_en = 1'b0;
        check_int("gemm controller computed the correct result C[1][1]", gemm_c_rd_data, 32'sd73);

        do_push(OP_STORE_OUTPUT, (1 << t_exec), 8'd0, 8'd100, 4, 0, 0, 0, t_store);
        while (!done_mask[t_store]) @(negedge clk);
        @(negedge clk);
        check_int("store output wrote the pre loaded output sram pattern out", ext_output_mem[100], 32'sd900);
        check_int("store output wrote the last element correctly", ext_output_mem[103], 32'sd903);
        check_bit("whole pipeline is idle at the end", idle, 1'b1);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
