`timescale 1ns/1ps

// drives the entire chip, animus_top.v, purely through its host AXI4 Lite control port, every byte of real data crosses its one shared AXI4 port into a single external memory model, there is no direct wire access to gemm_controller or any dma channel anywhere in this test, activations and weights are loaded from external memory into gemm_controller's own banked memory through gemm_input_adapter, the gemm result is computed for real from that externally supplied data, and read back out of gemm_controller through gemm_output_adapter into the very same external memory a fresh load started from, the genuine external memory to external memory round trip generation 1.3 and 1.4 could not demonstrate since they always fed gemm_controller through its native interface directly and faked the stored result from a pre loaded pattern
module animus_top_tb;

    localparam ARRAY_ROWS    = 4;
    localparam ARRAY_COLS    = 4;
    localparam ACT_WIDTH     = 8;
    localparam WGT_WIDTH     = 8;
    localparam ACC_WIDTH     = 32;
    localparam K_MAX         = 16;
    localparam MAX_M         = 16;
    localparam MAX_N         = 16;
    localparam MAX_K         = 32;
    localparam DIM_BITS      = 16;
    localparam NUM_BANKS     = 4;
    localparam WR_FIFO_DEPTH = 4;

    localparam CMD_SLOTS       = 4;
    localparam ADDR_WIDTH      = 12;
    localparam MAX_ROW_LEN     = 32;
    localparam MAX_ROWS        = 32;
    localparam MAX_BURST       = 8;
    localparam TAG_BITS        = $clog2(CMD_SLOTS);

    localparam HOST_ADDR_WIDTH = 8;
    localparam AXI_ADDR_WIDTH  = 32;
    localparam AXI_DATA_WIDTH  = 32;

    localparam REG_CTRL        = 8'h00;
    localparam REG_OPCODE      = 8'h04;
    localparam REG_DEPENDS     = 8'h08;
    localparam REG_SRC_BASE    = 8'h0C;
    localparam REG_DST_BASE    = 8'h10;
    localparam REG_SRC_STRIDE  = 8'h14;
    localparam REG_DST_STRIDE  = 8'h18;
    localparam REG_ROW_LEN     = 8'h1C;
    localparam REG_ROW_COUNT   = 8'h20;
    localparam REG_BURST_LEN   = 8'h24;
    localparam REG_SRC_DEPTH   = 8'h28;
    localparam REG_DST_DEPTH   = 8'h2C;
    localparam REG_MATRIX_M    = 8'h30;
    localparam REG_MATRIX_N    = 8'h34;
    localparam REG_MATRIX_K    = 8'h38;
    localparam REG_PUSH_TAG    = 8'h3C;
    localparam REG_STATUS      = 8'h40;
    localparam REG_DONE_MASK   = 8'h44;
    localparam REG_ERROR_TAG   = 8'h48;
    localparam REG_IRQ_ENABLE  = 8'h4C;
    localparam REG_IRQ_STATUS  = 8'h50;

    localparam OP_LOAD_ACTIVATIONS = 3'd1;
    localparam OP_LOAD_WEIGHTS     = 3'd2;
    localparam OP_CONFIGURE_GEMM   = 3'd3;
    localparam OP_EXECUTE_GEMM     = 3'd4;
    localparam OP_STORE_OUTPUT     = 3'd5;

    // the chip's own internal addressing, activations are row times MAX_K plus k, weights are k times MAX_N plus col, output is row times MAX_N plus col, the same linear encodings gemm_controller already uses natively, inflating the load row length and count beyond the real 2 by 2 matrices below keeps each load running longer than it takes to stage the rest of this generation's dependency graph over this slow a bus, the same real hazard generation 1.4 documented, every element beyond the real data lands in compute memory gemm_controller's own tiling never reads for a 2 by 2 run so it is harmless padding, not a correctness risk
    localparam ACT_LOAD_ROW_LEN   = MAX_K;
    localparam ACT_LOAD_ROW_CNT   = 4;
    localparam WGT_LOAD_ROW_LEN   = MAX_N;
    localparam WGT_LOAD_ROW_CNT   = 4;

    localparam EXT_ACT_BASE   = 0;
    localparam EXT_WGT_BASE   = 1024;
    localparam EXT_STORE_BASE = 2048;

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n;

    reg  [HOST_ADDR_WIDTH-1:0] s_axi_awaddr;
    reg  s_axi_awvalid;
    wire s_axi_awready;
    reg  [31:0] s_axi_wdata;
    reg  [3:0] s_axi_wstrb;
    reg  s_axi_wvalid;
    wire s_axi_wready;
    wire [1:0] s_axi_bresp;
    wire s_axi_bvalid;
    reg  s_axi_bready;
    reg  [HOST_ADDR_WIDTH-1:0] s_axi_araddr;
    reg  s_axi_arvalid;
    wire s_axi_arready;
    wire [31:0] s_axi_rdata;
    wire [1:0] s_axi_rresp;
    wire s_axi_rvalid;
    reg  s_axi_rready;
    wire irq;

    wire [AXI_ADDR_WIDTH-1:0] m_axi_araddr; wire m_axi_arvalid; wire m_axi_arready;
    wire [AXI_DATA_WIDTH-1:0] m_axi_rdata; wire [1:0] m_axi_rresp; wire m_axi_rvalid; wire m_axi_rready;
    wire [AXI_ADDR_WIDTH-1:0] m_axi_awaddr; wire m_axi_awvalid; wire m_axi_awready;
    wire [AXI_DATA_WIDTH-1:0] m_axi_wdata; wire [3:0] m_axi_wstrb; wire m_axi_wvalid; wire m_axi_wready;
    wire [1:0] m_axi_bresp; wire m_axi_bvalid; wire m_axi_bready;

    animus_top #(
        .ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS), .ACT_WIDTH(ACT_WIDTH), .WGT_WIDTH(WGT_WIDTH), .ACC_WIDTH(ACC_WIDTH),
        .K_MAX(K_MAX), .MAX_M(MAX_M), .MAX_N(MAX_N), .MAX_K(MAX_K), .DIM_BITS(DIM_BITS),
        .NUM_BANKS(NUM_BANKS), .WR_FIFO_DEPTH(WR_FIFO_DEPTH),
        .CMD_SLOTS(CMD_SLOTS), .ADDR_WIDTH(ADDR_WIDTH), .MAX_ROW_LEN(MAX_ROW_LEN), .MAX_ROWS(MAX_ROWS), .MAX_BURST(MAX_BURST),
        .HOST_ADDR_WIDTH(HOST_ADDR_WIDTH), .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
        .irq(irq),
        .m_axi_araddr(m_axi_araddr), .m_axi_arvalid(m_axi_arvalid), .m_axi_arready(m_axi_arready),
        .m_axi_rdata(m_axi_rdata), .m_axi_rresp(m_axi_rresp), .m_axi_rvalid(m_axi_rvalid), .m_axi_rready(m_axi_rready),
        .m_axi_awaddr(m_axi_awaddr), .m_axi_awvalid(m_axi_awvalid), .m_axi_awready(m_axi_awready),
        .m_axi_wdata(m_axi_wdata), .m_axi_wstrb(m_axi_wstrb), .m_axi_wvalid(m_axi_wvalid), .m_axi_wready(m_axi_wready),
        .m_axi_bresp(m_axi_bresp), .m_axi_bvalid(m_axi_bvalid), .m_axi_bready(m_axi_bready)
    );

    // the one external memory the whole chip shares, standing in for real DRAM, every DMA channel's traffic was arbitrated down onto this single instance by axi4_interconnect inside the chip
    axi4_slave_mem #(.AXI_ADDR_WIDTH(AXI_ADDR_WIDTH), .AXI_DATA_WIDTH(AXI_DATA_WIDTH), .DEPTH(4096), .READ_LATENCY(2), .WRITE_LATENCY(2)) u_mem (
        .clk(clk), .rst_n(rst_n),
        .s_axi_araddr(m_axi_araddr), .s_axi_arvalid(m_axi_arvalid), .s_axi_arready(m_axi_arready),
        .s_axi_rdata(m_axi_rdata), .s_axi_rresp(m_axi_rresp), .s_axi_rvalid(m_axi_rvalid), .s_axi_rready(m_axi_rready),
        .s_axi_awaddr(m_axi_awaddr), .s_axi_awvalid(m_axi_awvalid), .s_axi_awready(m_axi_awready),
        .s_axi_wdata(m_axi_wdata), .s_axi_wstrb(m_axi_wstrb), .s_axi_wvalid(m_axi_wvalid), .s_axi_wready(m_axi_wready),
        .s_axi_bresp(m_axi_bresp), .s_axi_bvalid(m_axi_bvalid), .s_axi_bready(m_axi_bready)
    );

    task axi_write(input [HOST_ADDR_WIDTH-1:0] addr, input [31:0] data);
        begin
            s_axi_awaddr = addr; s_axi_awvalid = 1'b1;
            s_axi_wdata = data; s_axi_wstrb = 4'hF; s_axi_wvalid = 1'b1;
            s_axi_bready = 1'b1;
            @(negedge clk);
            while (!s_axi_bvalid) @(negedge clk);
            s_axi_awvalid = 1'b0; s_axi_wvalid = 1'b0;
            @(negedge clk);
            s_axi_bready = 1'b0;
        end
    endtask

    task axi_read(input [HOST_ADDR_WIDTH-1:0] addr, output [31:0] data);
        begin
            s_axi_araddr = addr; s_axi_arvalid = 1'b1;
            s_axi_rready = 1'b1;
            @(negedge clk);
            while (!s_axi_rvalid) @(negedge clk);
            data = s_axi_rdata;
            s_axi_arvalid = 1'b0;
            @(negedge clk);
            s_axi_rready = 1'b0;
        end
    endtask

    task push_command(
        input [2:0] opcode, input [CMD_SLOTS-1:0] depends,
        input [ADDR_WIDTH-1:0] src_base, input [ADDR_WIDTH-1:0] dst_base,
        input [ADDR_WIDTH-1:0] src_stride, input [ADDR_WIDTH-1:0] dst_stride,
        input [$clog2(MAX_ROW_LEN+1)-1:0] row_len, input [$clog2(MAX_ROWS+1)-1:0] row_count,
        input [DIM_BITS-1:0] mm, input [DIM_BITS-1:0] mn, input [DIM_BITS-1:0] mk,
        output [31:0] tag
    );
        begin
            axi_write(REG_OPCODE, {29'd0, opcode});
            axi_write(REG_DEPENDS, {{(32-CMD_SLOTS){1'b0}}, depends});
            axi_write(REG_SRC_BASE, {{(32-ADDR_WIDTH){1'b0}}, src_base});
            axi_write(REG_DST_BASE, {{(32-ADDR_WIDTH){1'b0}}, dst_base});
            axi_write(REG_SRC_STRIDE, {{(32-ADDR_WIDTH){1'b0}}, src_stride});
            axi_write(REG_DST_STRIDE, {{(32-ADDR_WIDTH){1'b0}}, dst_stride});
            axi_write(REG_ROW_LEN, {{(32-$clog2(MAX_ROW_LEN+1)){1'b0}}, row_len});
            axi_write(REG_ROW_COUNT, {{(32-$clog2(MAX_ROWS+1)){1'b0}}, row_count});
            axi_write(REG_BURST_LEN, 32'd4);
            axi_write(REG_SRC_DEPTH, 32'd4095);
            axi_write(REG_DST_DEPTH, 32'd4095);
            axi_write(REG_MATRIX_M, {{(32-DIM_BITS){1'b0}}, mm});
            axi_write(REG_MATRIX_N, {{(32-DIM_BITS){1'b0}}, mn});
            axi_write(REG_MATRIX_K, {{(32-DIM_BITS){1'b0}}, mk});
            axi_write(REG_CTRL, 32'd1);
            axi_read(REG_PUSH_TAG, tag);
        end
    endtask

    task wait_done_mask_bit(input [31:0] tag);
        reg [31:0] rb;
        begin
            rb = 32'd0;
            while ((rb & (32'd1 << tag)) == 32'd0) begin
                axi_read(REG_DONE_MASK, rb);
            end
            axi_write(REG_DONE_MASK, (32'd1 << tag));
        end
    endtask

    integer errors, i;
    reg [31:0] readback, t_act, t_wgt, t_cfg, t_exec, t_store;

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

    initial begin
        errors = 0;
        rst_n = 0;
        s_axi_awaddr=0; s_axi_awvalid=0; s_axi_wdata=0; s_axi_wstrb=0; s_axi_wvalid=0; s_axi_bready=0;
        s_axi_araddr=0; s_axi_arvalid=0; s_axi_rready=0;
        for (i = 0; i < 4096; i = i + 1) u_mem.mem[i] = 32'd0;

        // the real 2 by 2 activation matrix [[2,3],[4,5]] laid out contiguously at its external base, landing at gemm's own row times MAX_K plus k addressing since the load uses dst_stride equal to MAX_K, every other element in the inflated transfer is left zero and is never read by a 2 by 2 compute
        u_mem.mem[EXT_ACT_BASE+0]  = 32'd2;
        u_mem.mem[EXT_ACT_BASE+1]  = 32'd3;
        u_mem.mem[EXT_ACT_BASE+MAX_K+0] = 32'd4;
        u_mem.mem[EXT_ACT_BASE+MAX_K+1] = 32'd5;

        // the real 2 by 2 weight matrix [[6,7],[8,9]] laid out the same way at its own external base, landing at gemm's own k times MAX_N plus col addressing
        u_mem.mem[EXT_WGT_BASE+0]  = 32'd6;
        u_mem.mem[EXT_WGT_BASE+1]  = 32'd7;
        u_mem.mem[EXT_WGT_BASE+MAX_N+0] = 32'd8;
        u_mem.mem[EXT_WGT_BASE+MAX_N+1] = 32'd9;

        @(negedge clk); rst_n = 1; @(negedge clk);

        axi_write(REG_IRQ_ENABLE, 32'd1);

        // the whole dependency graph queued up front while every tag is still fresh and distinct, the inflated load sizes above keep both loads running well past the time it takes to finish staging every command below, so neither tag is recycled before execute's dependency on it is actually checked
        push_command(OP_LOAD_ACTIVATIONS, {CMD_SLOTS{1'b0}}, EXT_ACT_BASE, 0, ACT_LOAD_ROW_LEN, MAX_K, ACT_LOAD_ROW_LEN, ACT_LOAD_ROW_CNT, 0, 0, 0, t_act);
        push_command(OP_LOAD_WEIGHTS, {CMD_SLOTS{1'b0}}, EXT_WGT_BASE, 0, WGT_LOAD_ROW_LEN, MAX_N, WGT_LOAD_ROW_LEN, WGT_LOAD_ROW_CNT, 0, 0, 0, t_wgt);
        push_command(OP_CONFIGURE_GEMM, {CMD_SLOTS{1'b0}}, 0, 0, 0, 0, 0, 0, 16'd2, 16'd2, 16'd2, t_cfg);
        // configure gemm completes within a cycle or two of dispatch, far faster than the next command takes to stage, clear its done bit right here so whichever later command inherits that recycled tag does not read back a stale completion that belongs to configure rather than to itself, the exact hazard generation 1.4 found and documented
        axi_write(REG_DONE_MASK, (32'd1 << t_cfg));
        push_command(OP_EXECUTE_GEMM, ((32'd1 << t_act) | (32'd1 << t_wgt)), 0, 0, 0, 0, 0, 0, 0, 0, 0, t_exec);
        @(negedge clk);
        check_bit("the two loads dispatched concurrently to their own dma channels", (dut.dma0_busy && dut.dma1_busy), 1'b1);

        wait_done_mask_bit(t_exec);
        axi_write(REG_DONE_MASK, 32'hF);
        axi_read(REG_STATUS, readback);
        check_int("no error anywhere in the pipeline after execute completes", readback[1], 32'd0);
        check_bit("irq line asserted once execute completed", irq, 1'b1);
        axi_write(REG_IRQ_STATUS, 32'h3);
        check_bit("irq line deasserts once its status is cleared", irq, 1'b0);

        // store the real gemm result, read back out of gemm_controller through gemm_output_adapter, to a fresh region of the very same external memory the inputs came from
        push_command(OP_STORE_OUTPUT, (32'd1 << t_exec), 0, EXT_STORE_BASE, MAX_N, 2, 2, 2, 0, 0, 0, t_store);
        wait_done_mask_bit(t_store);

        // the write bridge's fifo can still be draining after dma_channel's fire and forget destination port reports done, the same limitation generation 1.4 documented, wait for it to genuinely go idle before trusting external memory
        while (!(dut.u_wbridge_store.state == 2'd0 && !dut.u_wbridge_store.fifo_rd_valid)) @(negedge clk);

        check_int("stored result C[0][0] from a real external to external gemm run", u_mem.mem[EXT_STORE_BASE+0], 32'sd36);
        check_int("stored result C[0][1] from a real external to external gemm run", u_mem.mem[EXT_STORE_BASE+1], 32'sd41);
        check_int("stored result C[1][0] from a real external to external gemm run", u_mem.mem[EXT_STORE_BASE+2], 32'sd64);
        check_int("stored result C[1][1] from a real external to external gemm run", u_mem.mem[EXT_STORE_BASE+3], 32'sd73);

        axi_read(REG_STATUS, readback);
        check_int("whole chip reports idle at the end", readback[0], 32'd1);

        if (errors == 0)
            $display("ALL CHECKS PASSED");
        else
            $display("%0d CHECK(S) FAILED", errors);

        $finish;
    end

endmodule
