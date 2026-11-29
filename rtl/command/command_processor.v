// decodes and queues LOAD_ACTIVATIONS, LOAD_WEIGHTS, CONFIGURE_GEMM, EXECUTE_GEMM and STORE_OUTPUT commands into a small slot scoreboard and dispatches each to whichever of three DMA style resources or the GEMM resource it targets, once every slot it depends on has completed, so independent commands such as the two loads can run concurrently while execute waits on both, each DMA resource is permanently wired to its own pair of memories just like a real channel, not a crossbar, so loads and the store each get their own resource
module command_processor #(
    parameter CMD_SLOTS   = 4,
    parameter ADDR_WIDTH  = 16,
    parameter MAX_ROW_LEN = 256,
    parameter MAX_ROWS    = 64,
    parameter MAX_BURST   = 32,
    parameter DIM_BITS    = 16
) (
    input  wire clk,
    input  wire rst_n,

    input  wire                        push_valid,
    output wire                        push_ready,
    input  wire [2:0]                  push_opcode,
    input  wire [CMD_SLOTS-1:0]        push_depends_mask,
    input  wire [$clog2(MAX_ROW_LEN+1)-1:0] push_row_len,
    input  wire [$clog2(MAX_ROWS+1)-1:0]    push_row_count,
    input  wire [ADDR_WIDTH-1:0]       push_src_base,
    input  wire [ADDR_WIDTH-1:0]       push_dst_base,
    input  wire [ADDR_WIDTH-1:0]       push_src_stride,
    input  wire [ADDR_WIDTH-1:0]       push_dst_stride,
    input  wire [$clog2(MAX_BURST+1)-1:0] push_burst_len,
    input  wire [ADDR_WIDTH-1:0]       push_src_depth,
    input  wire [ADDR_WIDTH-1:0]       push_dst_depth,
    input  wire [DIM_BITS-1:0]         push_matrix_m,
    input  wire [DIM_BITS-1:0]         push_matrix_n,
    input  wire [DIM_BITS-1:0]         push_matrix_k,
    output wire [$clog2(CMD_SLOTS)-1:0] push_tag,

    output wire                        idle,
    output reg  [CMD_SLOTS-1:0]        done_mask,
    output reg                         error,
    output reg  [$clog2(CMD_SLOTS)-1:0] error_tag,

    output wire                        dma0_start,
    output wire [$clog2(MAX_ROW_LEN+1)-1:0] dma0_row_len,
    output wire [$clog2(MAX_ROWS+1)-1:0]    dma0_row_count,
    output wire [ADDR_WIDTH-1:0]       dma0_src_base,
    output wire [ADDR_WIDTH-1:0]       dma0_dst_base,
    output wire [ADDR_WIDTH-1:0]       dma0_src_stride,
    output wire [ADDR_WIDTH-1:0]       dma0_dst_stride,
    output wire [$clog2(MAX_BURST+1)-1:0] dma0_burst_len,
    output wire [ADDR_WIDTH-1:0]       dma0_src_depth,
    output wire [ADDR_WIDTH-1:0]       dma0_dst_depth,
    input  wire                        dma0_busy,
    input  wire                        dma0_done,
    input  wire                        dma0_error,

    output wire                        dma1_start,
    output wire [$clog2(MAX_ROW_LEN+1)-1:0] dma1_row_len,
    output wire [$clog2(MAX_ROWS+1)-1:0]    dma1_row_count,
    output wire [ADDR_WIDTH-1:0]       dma1_src_base,
    output wire [ADDR_WIDTH-1:0]       dma1_dst_base,
    output wire [ADDR_WIDTH-1:0]       dma1_src_stride,
    output wire [ADDR_WIDTH-1:0]       dma1_dst_stride,
    output wire [$clog2(MAX_BURST+1)-1:0] dma1_burst_len,
    output wire [ADDR_WIDTH-1:0]       dma1_src_depth,
    output wire [ADDR_WIDTH-1:0]       dma1_dst_depth,
    input  wire                        dma1_busy,
    input  wire                        dma1_done,
    input  wire                        dma1_error,

    output wire                        dma2_start,
    output wire [$clog2(MAX_ROW_LEN+1)-1:0] dma2_row_len,
    output wire [$clog2(MAX_ROWS+1)-1:0]    dma2_row_count,
    output wire [ADDR_WIDTH-1:0]       dma2_src_base,
    output wire [ADDR_WIDTH-1:0]       dma2_dst_base,
    output wire [ADDR_WIDTH-1:0]       dma2_src_stride,
    output wire [ADDR_WIDTH-1:0]       dma2_dst_stride,
    output wire [$clog2(MAX_BURST+1)-1:0] dma2_burst_len,
    output wire [ADDR_WIDTH-1:0]       dma2_src_depth,
    output wire [ADDR_WIDTH-1:0]       dma2_dst_depth,
    input  wire                        dma2_busy,
    input  wire                        dma2_done,
    input  wire                        dma2_error,

    output wire                        gemm_start,
    output wire [DIM_BITS-1:0]         gemm_matrix_m,
    output wire [DIM_BITS-1:0]         gemm_matrix_n,
    output wire [DIM_BITS-1:0]         gemm_matrix_k,
    input  wire                        gemm_busy,
    input  wire                        gemm_done,
    input  wire                        gemm_error
);

    localparam ROW_LEN_BITS = $clog2(MAX_ROW_LEN + 1);
    localparam ROWS_BITS    = $clog2(MAX_ROWS + 1);
    localparam BURST_BITS   = $clog2(MAX_BURST + 1);
    localparam TAG_BITS     = $clog2(CMD_SLOTS);

    localparam OP_NOP             = 3'd0;
    localparam OP_LOAD_ACTIVATIONS = 3'd1;
    localparam OP_LOAD_WEIGHTS     = 3'd2;
    localparam OP_CONFIGURE_GEMM   = 3'd3;
    localparam OP_EXECUTE_GEMM     = 3'd4;
    localparam OP_STORE_OUTPUT     = 3'd5;

    generate
        if (CMD_SLOTS < 2) begin : PARAM_CHECK_CMD_SLOTS
            command_processor_requires_CMD_SLOTS_to_be_at_least_2 violation();
        end
    endgenerate

    reg [CMD_SLOTS-1:0] slot_valid;
    reg [CMD_SLOTS-1:0] slot_issued;
    reg [2:0] slot_opcode [0:CMD_SLOTS-1];
    reg [CMD_SLOTS-1:0] slot_depends [0:CMD_SLOTS-1];
    reg [ROW_LEN_BITS-1:0] slot_row_len [0:CMD_SLOTS-1];
    reg [ROWS_BITS-1:0] slot_row_count [0:CMD_SLOTS-1];
    reg [ADDR_WIDTH-1:0] slot_src_base [0:CMD_SLOTS-1];
    reg [ADDR_WIDTH-1:0] slot_dst_base [0:CMD_SLOTS-1];
    reg [ADDR_WIDTH-1:0] slot_src_stride [0:CMD_SLOTS-1];
    reg [ADDR_WIDTH-1:0] slot_dst_stride [0:CMD_SLOTS-1];
    reg [BURST_BITS-1:0] slot_burst_len [0:CMD_SLOTS-1];
    reg [ADDR_WIDTH-1:0] slot_src_depth [0:CMD_SLOTS-1];
    reg [ADDR_WIDTH-1:0] slot_dst_depth [0:CMD_SLOTS-1];
    reg [DIM_BITS-1:0] slot_matrix_m [0:CMD_SLOTS-1];
    reg [DIM_BITS-1:0] slot_matrix_n [0:CMD_SLOTS-1];
    reg [DIM_BITS-1:0] slot_matrix_k [0:CMD_SLOTS-1];

    reg [CMD_SLOTS-1:0] completed;

    function automatic [TAG_BITS-1:0] f_first_set;
        input [CMD_SLOTS-1:0] v;
        integer i;
        begin
            f_first_set = {TAG_BITS{1'b0}};
            for (i = CMD_SLOTS - 1; i >= 0; i = i - 1)
                if (v[i]) f_first_set = i[TAG_BITS-1:0];
        end
    endfunction

    wire [CMD_SLOTS-1:0] free_slots = ~slot_valid;
    wire [TAG_BITS-1:0] next_free_tag = f_first_set(free_slots);
    assign push_ready = |free_slots;
    assign push_tag    = next_free_tag;
    wire do_push = push_valid && push_ready;

    wire [CMD_SLOTS-1:0] wants_dma0, wants_dma1, wants_dma2, wants_gemm_exec, wants_gemm_cfg;
    wire [CMD_SLOTS-1:0] deps_met;

    genvar gi;
    generate
        for (gi = 0; gi < CMD_SLOTS; gi = gi + 1) begin : SLOT_DECODE
            assign wants_dma0[gi]      = (slot_opcode[gi] == OP_LOAD_ACTIVATIONS);
            assign wants_dma1[gi]      = (slot_opcode[gi] == OP_LOAD_WEIGHTS);
            assign wants_dma2[gi]      = (slot_opcode[gi] == OP_STORE_OUTPUT);
            assign wants_gemm_exec[gi] = (slot_opcode[gi] == OP_EXECUTE_GEMM);
            assign wants_gemm_cfg[gi]  = (slot_opcode[gi] == OP_CONFIGURE_GEMM);
            assign deps_met[gi]        = (slot_depends[gi] & completed) == slot_depends[gi];
        end
    endgenerate

    wire [CMD_SLOTS-1:0] eligible_dma0      = slot_valid & ~slot_issued & deps_met & wants_dma0;
    wire [CMD_SLOTS-1:0] eligible_dma1      = slot_valid & ~slot_issued & deps_met & wants_dma1;
    wire [CMD_SLOTS-1:0] eligible_dma2      = slot_valid & ~slot_issued & deps_met & wants_dma2;
    wire [CMD_SLOTS-1:0] eligible_gemm_exec = slot_valid & ~slot_issued & deps_met & wants_gemm_exec;
    wire [CMD_SLOTS-1:0] eligible_gemm_cfg  = slot_valid & ~slot_issued & deps_met & wants_gemm_cfg;

    wire [TAG_BITS-1:0] dma0_pick      = f_first_set(eligible_dma0);
    wire [TAG_BITS-1:0] dma1_pick      = f_first_set(eligible_dma1);
    wire [TAG_BITS-1:0] dma2_pick      = f_first_set(eligible_dma2);
    wire [TAG_BITS-1:0] gemm_exec_pick = f_first_set(eligible_gemm_exec);
    wire [TAG_BITS-1:0] gemm_cfg_pick  = f_first_set(eligible_gemm_cfg);

    // a resource reports busy and done on the same cycle it finishes, so it is still mid transition out of its own completion logic that cycle and will not see a new start pulse, these shadow flags hold a resource occupied for one extra cycle past done or error so a new dispatch never lands on that same cycle
    reg dma0_occupied, dma1_occupied, dma2_occupied, gemm_occupied;

    wire dispatch_dma0_now      = !dma0_occupied && (|eligible_dma0);
    wire dispatch_dma1_now      = !dma1_occupied && (|eligible_dma1);
    wire dispatch_dma2_now      = !dma2_occupied && (|eligible_dma2);
    wire dispatch_gemm_exec_now = !gemm_occupied && (|eligible_gemm_exec);
    wire dispatch_gemm_cfg_now  = |eligible_gemm_cfg;

    reg [TAG_BITS-1:0] dma0_active_tag, dma1_active_tag, dma2_active_tag, gemm_active_tag;
    reg [DIM_BITS-1:0] cached_matrix_m, cached_matrix_n, cached_matrix_k;

    wire [TAG_BITS-1:0] dma0_src_tag = dispatch_dma0_now ? dma0_pick : dma0_active_tag;
    wire [TAG_BITS-1:0] dma1_src_tag = dispatch_dma1_now ? dma1_pick : dma1_active_tag;
    wire [TAG_BITS-1:0] dma2_src_tag = dispatch_dma2_now ? dma2_pick : dma2_active_tag;

    assign dma0_start      = dispatch_dma0_now;
    assign dma0_row_len    = slot_row_len[dma0_src_tag];
    assign dma0_row_count  = slot_row_count[dma0_src_tag];
    assign dma0_src_base   = slot_src_base[dma0_src_tag];
    assign dma0_dst_base   = slot_dst_base[dma0_src_tag];
    assign dma0_src_stride = slot_src_stride[dma0_src_tag];
    assign dma0_dst_stride = slot_dst_stride[dma0_src_tag];
    assign dma0_burst_len  = slot_burst_len[dma0_src_tag];
    assign dma0_src_depth  = slot_src_depth[dma0_src_tag];
    assign dma0_dst_depth  = slot_dst_depth[dma0_src_tag];

    assign dma1_start      = dispatch_dma1_now;
    assign dma1_row_len    = slot_row_len[dma1_src_tag];
    assign dma1_row_count  = slot_row_count[dma1_src_tag];
    assign dma1_src_base   = slot_src_base[dma1_src_tag];
    assign dma1_dst_base   = slot_dst_base[dma1_src_tag];
    assign dma1_src_stride = slot_src_stride[dma1_src_tag];
    assign dma1_dst_stride = slot_dst_stride[dma1_src_tag];
    assign dma1_burst_len  = slot_burst_len[dma1_src_tag];
    assign dma1_src_depth  = slot_src_depth[dma1_src_tag];
    assign dma1_dst_depth  = slot_dst_depth[dma1_src_tag];

    assign dma2_start      = dispatch_dma2_now;
    assign dma2_row_len    = slot_row_len[dma2_src_tag];
    assign dma2_row_count  = slot_row_count[dma2_src_tag];
    assign dma2_src_base   = slot_src_base[dma2_src_tag];
    assign dma2_dst_base   = slot_dst_base[dma2_src_tag];
    assign dma2_src_stride = slot_src_stride[dma2_src_tag];
    assign dma2_dst_stride = slot_dst_stride[dma2_src_tag];
    assign dma2_burst_len  = slot_burst_len[dma2_src_tag];
    assign dma2_src_depth  = slot_src_depth[dma2_src_tag];
    assign dma2_dst_depth  = slot_dst_depth[dma2_src_tag];

    assign gemm_start    = dispatch_gemm_exec_now;
    assign gemm_matrix_m = cached_matrix_m;
    assign gemm_matrix_n = cached_matrix_n;
    assign gemm_matrix_k = cached_matrix_k;

    assign idle = (slot_valid == {CMD_SLOTS{1'b0}});

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            slot_valid  <= {CMD_SLOTS{1'b0}};
            slot_issued <= {CMD_SLOTS{1'b0}};
            completed   <= {CMD_SLOTS{1'b0}};
            done_mask   <= {CMD_SLOTS{1'b0}};
            error       <= 1'b0;
            error_tag   <= {TAG_BITS{1'b0}};
            dma0_active_tag <= {TAG_BITS{1'b0}};
            dma1_active_tag <= {TAG_BITS{1'b0}};
            dma2_active_tag <= {TAG_BITS{1'b0}};
            gemm_active_tag <= {TAG_BITS{1'b0}};
            dma0_occupied   <= 1'b0;
            dma1_occupied   <= 1'b0;
            dma2_occupied   <= 1'b0;
            gemm_occupied   <= 1'b0;
            cached_matrix_m <= {DIM_BITS{1'b0}};
            cached_matrix_n <= {DIM_BITS{1'b0}};
            cached_matrix_k <= {DIM_BITS{1'b0}};
        end else begin
            done_mask <= {CMD_SLOTS{1'b0}};
            error     <= 1'b0;

            if (do_push) begin
                slot_valid[next_free_tag]      <= 1'b1;
                slot_issued[next_free_tag]     <= 1'b0;
                completed[next_free_tag]       <= 1'b0;
                slot_opcode[next_free_tag]     <= push_opcode;
                slot_depends[next_free_tag]    <= push_depends_mask;
                slot_row_len[next_free_tag]    <= push_row_len;
                slot_row_count[next_free_tag]  <= push_row_count;
                slot_src_base[next_free_tag]   <= push_src_base;
                slot_dst_base[next_free_tag]   <= push_dst_base;
                slot_src_stride[next_free_tag] <= push_src_stride;
                slot_dst_stride[next_free_tag] <= push_dst_stride;
                slot_burst_len[next_free_tag]  <= push_burst_len;
                slot_src_depth[next_free_tag]  <= push_src_depth;
                slot_dst_depth[next_free_tag]  <= push_dst_depth;
                slot_matrix_m[next_free_tag]   <= push_matrix_m;
                slot_matrix_n[next_free_tag]   <= push_matrix_n;
                slot_matrix_k[next_free_tag]   <= push_matrix_k;
            end

            if (dispatch_dma0_now) begin
                slot_issued[dma0_pick] <= 1'b1;
                dma0_active_tag <= dma0_pick;
                dma0_occupied   <= 1'b1;
            end else if (dma0_done || dma0_error) begin
                dma0_occupied <= 1'b0;
            end

            if (dispatch_dma1_now) begin
                slot_issued[dma1_pick] <= 1'b1;
                dma1_active_tag <= dma1_pick;
                dma1_occupied   <= 1'b1;
            end else if (dma1_done || dma1_error) begin
                dma1_occupied <= 1'b0;
            end

            if (dispatch_dma2_now) begin
                slot_issued[dma2_pick] <= 1'b1;
                dma2_active_tag <= dma2_pick;
                dma2_occupied   <= 1'b1;
            end else if (dma2_done || dma2_error) begin
                dma2_occupied <= 1'b0;
            end

            if (dispatch_gemm_exec_now) begin
                slot_issued[gemm_exec_pick] <= 1'b1;
                gemm_active_tag <= gemm_exec_pick;
                gemm_occupied   <= 1'b1;
            end else if (gemm_done || gemm_error) begin
                gemm_occupied <= 1'b0;
            end
            if (dispatch_gemm_cfg_now) begin
                slot_issued[gemm_cfg_pick] <= 1'b1;
                slot_valid[gemm_cfg_pick]  <= 1'b0;
                completed[gemm_cfg_pick]   <= 1'b1;
                done_mask[gemm_cfg_pick]   <= 1'b1;
                cached_matrix_m <= slot_matrix_m[gemm_cfg_pick];
                cached_matrix_n <= slot_matrix_n[gemm_cfg_pick];
                cached_matrix_k <= slot_matrix_k[gemm_cfg_pick];
            end

            if (dma0_done || dma0_error) begin
                slot_valid[dma0_active_tag] <= 1'b0;
                if (dma0_done) begin
                    completed[dma0_active_tag] <= 1'b1;
                    done_mask[dma0_active_tag] <= 1'b1;
                end else begin
                    error     <= 1'b1;
                    error_tag <= dma0_active_tag;
                end
            end

            if (dma1_done || dma1_error) begin
                slot_valid[dma1_active_tag] <= 1'b0;
                if (dma1_done) begin
                    completed[dma1_active_tag] <= 1'b1;
                    done_mask[dma1_active_tag] <= 1'b1;
                end else begin
                    error     <= 1'b1;
                    error_tag <= dma1_active_tag;
                end
            end

            if (dma2_done || dma2_error) begin
                slot_valid[dma2_active_tag] <= 1'b0;
                if (dma2_done) begin
                    completed[dma2_active_tag] <= 1'b1;
                    done_mask[dma2_active_tag] <= 1'b1;
                end else begin
                    error     <= 1'b1;
                    error_tag <= dma2_active_tag;
                end
            end

            if (gemm_done || gemm_error) begin
                slot_valid[gemm_active_tag] <= 1'b0;
                if (gemm_done) begin
                    completed[gemm_active_tag] <= 1'b1;
                    done_mask[gemm_active_tag] <= 1'b1;
                end else begin
                    error     <= 1'b1;
                    error_tag <= gemm_active_tag;
                end
            end
        end
    end

endmodule
