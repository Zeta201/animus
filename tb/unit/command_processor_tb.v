`timescale 1ns/1ps

// a configurable latency mock execution unit standing in for a real DMA channel or GEMM controller, so this unit test can check command_processor.v's scheduling and dependency logic in isolation from the much slower real modules
module mock_resource #(parameter LATENCY = 3) (
    input  wire clk,
    input  wire rst_n,
    input  wire start,
    input  wire force_error,
    output reg  busy,
    output reg  done,
    output reg  error
);
    reg [7:0] cnt;
    reg       running;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 1'b0; done <= 1'b0; error <= 1'b0; cnt <= 8'd0; running <= 1'b0;
        end else begin
            done  <= 1'b0;
            error <= 1'b0;
            if (!running) begin
                busy <= 1'b0;
                if (start) begin
                    busy    <= 1'b1;
                    running <= 1'b1;
                    cnt     <= 8'd0;
                end
            end else begin
                if (cnt == LATENCY - 1) begin
                    busy    <= 1'b0;
                    running <= 1'b0;
                    if (force_error) error <= 1'b1;
                    else             done  <= 1'b1;
                end else begin
                    cnt <= cnt + 8'd1;
                end
            end
        end
    end
endmodule

module command_processor_tb;

    localparam CMD_SLOTS   = 4;
    localparam ADDR_WIDTH  = 16;
    localparam MAX_ROW_LEN = 256;
    localparam MAX_ROWS    = 64;
    localparam MAX_BURST   = 32;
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

    wire dma0_start, dma1_start, dma2_start, gemm_start;
    wire dma0_busy, dma0_done, dma1_busy, dma1_done, dma2_busy, dma2_done, gemm_busy, gemm_done;
    reg  dma0_force_error, dma1_force_error, dma2_force_error, gemm_force_error;
    wire dma0_error, dma1_error, dma2_error, gemm_error;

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
        .dma0_start(dma0_start), .dma0_row_len(), .dma0_row_count(), .dma0_src_base(), .dma0_dst_base(),
        .dma0_src_stride(), .dma0_dst_stride(), .dma0_burst_len(), .dma0_src_depth(), .dma0_dst_depth(),
        .dma0_busy(dma0_busy), .dma0_done(dma0_done), .dma0_error(dma0_error),
        .dma1_start(dma1_start), .dma1_row_len(), .dma1_row_count(), .dma1_src_base(), .dma1_dst_base(),
        .dma1_src_stride(), .dma1_dst_stride(), .dma1_burst_len(), .dma1_src_depth(), .dma1_dst_depth(),
        .dma1_busy(dma1_busy), .dma1_done(dma1_done), .dma1_error(dma1_error),
        .dma2_start(dma2_start), .dma2_row_len(), .dma2_row_count(), .dma2_src_base(), .dma2_dst_base(),
        .dma2_src_stride(), .dma2_dst_stride(), .dma2_burst_len(), .dma2_src_depth(), .dma2_dst_depth(),
        .dma2_busy(dma2_busy), .dma2_done(dma2_done), .dma2_error(dma2_error),
        .gemm_start(gemm_start), .gemm_matrix_m(), .gemm_matrix_n(), .gemm_matrix_k(),
        .gemm_busy(gemm_busy), .gemm_done(gemm_done), .gemm_error(gemm_error)
    );

    mock_resource #(.LATENCY(4)) u_dma0 (.clk(clk), .rst_n(rst_n), .start(dma0_start), .force_error(dma0_force_error), .busy(dma0_busy), .done(dma0_done), .error(dma0_error));
    mock_resource #(.LATENCY(3)) u_dma1 (.clk(clk), .rst_n(rst_n), .start(dma1_start), .force_error(dma1_force_error), .busy(dma1_busy), .done(dma1_done), .error(dma1_error));
    mock_resource #(.LATENCY(3)) u_dma2 (.clk(clk), .rst_n(rst_n), .start(dma2_start), .force_error(dma2_force_error), .busy(dma2_busy), .done(dma2_done), .error(dma2_error));
    mock_resource #(.LATENCY(6)) u_gemm (.clk(clk), .rst_n(rst_n), .start(gemm_start), .force_error(gemm_force_error), .busy(gemm_busy), .done(gemm_done), .error(gemm_error));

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

    task clear_push;
        begin
            push_valid = 1'b0; push_opcode = OP_NOP; push_depends_mask = {CMD_SLOTS{1'b0}};
            push_row_len = 0; push_row_count = 0; push_src_base = 0; push_dst_base = 0;
            push_src_stride = 0; push_dst_stride = 0; push_burst_len = 0; push_src_depth = 0; push_dst_depth = 0;
            push_matrix_m = 0; push_matrix_n = 0; push_matrix_k = 0;
        end
    endtask

    task do_push(input [2:0] opcode, input [CMD_SLOTS-1:0] depends, output [TAG_BITS-1:0] tag);
        begin
            push_valid = 1'b1;
            push_opcode = opcode;
            push_depends_mask = depends;
            tag = push_tag;
            @(negedge clk);
            push_valid = 1'b0;
        end
    endtask

    reg [TAG_BITS-1:0] t_act, t_wgt, t_cfg, t_exec, t_store;

    initial begin
        errors = 0;
        rst_n = 0;
        dma0_force_error = 0; dma1_force_error = 0; dma2_force_error = 0; gemm_force_error = 0;
        clear_push();
        @(negedge clk);
        check_bit("reset: idle", idle, 1'b1);
        check_bit("reset: push_ready", push_ready, 1'b1);
        rst_n = 1;
        @(negedge clk);

        do_push(OP_LOAD_ACTIVATIONS, {CMD_SLOTS{1'b0}}, t_act);
        do_push(OP_LOAD_WEIGHTS, {CMD_SLOTS{1'b0}}, t_wgt);
        @(negedge clk);
        check_bit("independent loads: dma0 busy", dma0_busy, 1'b1);
        check_bit("independent loads: dma1 busy", dma1_busy, 1'b1);

        do_push(OP_EXECUTE_GEMM, ((1 << t_act) | (1 << t_wgt)), t_exec);
        repeat (2) @(negedge clk);
        check_bit("execute gemm waits while a dependency is still running", gemm_busy, 1'b0);

        while (!(done_mask[t_act] || done_mask[t_wgt])) @(negedge clk);
        check_bit("execute gemm still waits after only one dependency finishes", gemm_busy, 1'b0);

        while (!gemm_busy) @(negedge clk);
        check_bit("execute gemm starts once both dependencies are complete", gemm_busy, 1'b1);

        while (!done_mask[t_exec]) @(negedge clk);
        @(negedge clk);
        check_bit("whole pipeline returns to idle", idle, 1'b1);

        do_push(OP_CONFIGURE_GEMM, {CMD_SLOTS{1'b0}}, t_cfg);
        check_bit("configure gemm never touches the gemm resource", gemm_busy, 1'b0);
        @(negedge clk);
        check_bit("configure gemm completes one cycle later, no resource delay", done_mask[t_cfg], 1'b1);

        dma0_force_error = 1'b0;
        do_push(OP_LOAD_ACTIVATIONS, {CMD_SLOTS{1'b0}}, t_act);
        do_push(OP_LOAD_WEIGHTS, {CMD_SLOTS{1'b0}}, t_wgt);
        do_push(OP_EXECUTE_GEMM, ((1 << t_act) | (1 << t_wgt)), t_exec);
        push_valid = 1'b1; push_opcode = OP_EXECUTE_GEMM; push_depends_mask = (1 << t_exec);
        @(negedge clk);
        push_valid = 1'b0;
        check_bit("queue full: push_ready drops once every slot is occupied", push_ready, 1'b0);
        while (!push_ready) @(negedge clk);
        check_bit("queue full: push_ready returns once a slot frees up", push_ready, 1'b1);
        while (!idle) @(negedge clk);

        begin : error_independence_check
            reg seen_error;
            reg [TAG_BITS-1:0] seen_error_tag;
            reg seen_wgt_done;
            seen_error = 1'b0; seen_wgt_done = 1'b0; seen_error_tag = {TAG_BITS{1'b0}};
            dma0_force_error = 1'b1;
            do_push(OP_LOAD_ACTIVATIONS, {CMD_SLOTS{1'b0}}, t_act);
            do_push(OP_LOAD_WEIGHTS, {CMD_SLOTS{1'b0}}, t_wgt);
            while (!(seen_error && seen_wgt_done)) begin
                @(negedge clk);
                if (error) begin seen_error = 1'b1; seen_error_tag = error_tag; end
                if (done_mask[t_wgt]) seen_wgt_done = 1'b1;
            end
            check_bit("errored resource reports error", seen_error, 1'b1);
            check_int("errored resource reports the right tag", seen_error_tag, t_act);
            check_bit("independent command still completes despite the error", seen_wgt_done, 1'b1);
        end
        dma0_force_error = 1'b0;
        while (!idle) @(negedge clk);

        do_push(OP_LOAD_ACTIVATIONS, {CMD_SLOTS{1'b0}}, t_act);
        @(negedge clk);
        check_bit("reset mid pipeline: busy beforehand", dma0_busy, 1'b1);
        rst_n = 0;
        @(negedge clk);
        check_bit("reset mid pipeline: cleared", dma0_busy, 1'b0);
        check_bit("reset mid pipeline: idle again", idle, 1'b1);
        rst_n = 1;
        @(negedge clk);
        do_push(OP_LOAD_ACTIVATIONS, {CMD_SLOTS{1'b0}}, t_act);
        while (!done_mask[t_act]) @(negedge clk);
        @(negedge clk);
        check_bit("valid run after reset completes cleanly", idle, 1'b1);

        do_push(OP_STORE_OUTPUT, {CMD_SLOTS{1'b0}}, t_store);
        @(negedge clk);
        check_bit("store output dispatches to its own dma resource", dma2_busy, 1'b1);
        check_bit("store output never touches the activation load resource", dma0_busy, 1'b0);
        while (!done_mask[t_store]) @(negedge clk);
        @(negedge clk);
        check_bit("store output completes cleanly", idle, 1'b1);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
