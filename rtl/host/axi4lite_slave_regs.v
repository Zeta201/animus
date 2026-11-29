// AXI4 Lite register slave exposing command_processor's push interface, status, and interrupts as a 32 bit memory mapped register file, so a host issues an accelerator command entirely through ordinary register writes, a write to CTRL bit 0 pulses push_valid for one cycle using whatever operand registers were staged beforehand
module axi4lite_slave_regs #(
    parameter AXI_ADDR_WIDTH = 8,
    parameter CMD_SLOTS      = 4,
    parameter ADDR_WIDTH     = 8,
    parameter MAX_ROW_LEN    = 64,
    parameter MAX_ROWS       = 8,
    parameter MAX_BURST      = 8,
    parameter DIM_BITS       = 16
) (
    input  wire clk,
    input  wire rst_n,

    input  wire [AXI_ADDR_WIDTH-1:0] s_axi_awaddr,
    input  wire                      s_axi_awvalid,
    output reg                       s_axi_awready,
    input  wire [31:0]               s_axi_wdata,
    input  wire [3:0]                s_axi_wstrb,
    input  wire                      s_axi_wvalid,
    output reg                       s_axi_wready,
    output reg  [1:0]                s_axi_bresp,
    output reg                       s_axi_bvalid,
    input  wire                      s_axi_bready,
    input  wire [AXI_ADDR_WIDTH-1:0] s_axi_araddr,
    input  wire                      s_axi_arvalid,
    output reg                       s_axi_arready,
    output reg  [31:0]               s_axi_rdata,
    output reg  [1:0]                s_axi_rresp,
    output reg                       s_axi_rvalid,
    input  wire                      s_axi_rready,

    output reg                         push_valid,
    input  wire                        push_ready,
    output wire [2:0]                  push_opcode,
    output wire [CMD_SLOTS-1:0]        push_depends_mask,
    output wire [$clog2(MAX_ROW_LEN+1)-1:0] push_row_len,
    output wire [$clog2(MAX_ROWS+1)-1:0]    push_row_count,
    output wire [ADDR_WIDTH-1:0]       push_src_base,
    output wire [ADDR_WIDTH-1:0]       push_dst_base,
    output wire [ADDR_WIDTH-1:0]       push_src_stride,
    output wire [ADDR_WIDTH-1:0]       push_dst_stride,
    output wire [$clog2(MAX_BURST+1)-1:0] push_burst_len,
    output wire [ADDR_WIDTH-1:0]       push_src_depth,
    output wire [ADDR_WIDTH-1:0]       push_dst_depth,
    output wire [DIM_BITS-1:0]         push_matrix_m,
    output wire [DIM_BITS-1:0]         push_matrix_n,
    output wire [DIM_BITS-1:0]         push_matrix_k,
    input  wire [$clog2(CMD_SLOTS)-1:0] push_tag,

    input  wire                        idle,
    input  wire [CMD_SLOTS-1:0]        done_mask,
    input  wire                        error,
    input  wire [$clog2(CMD_SLOTS)-1:0] error_tag,

    output wire irq
);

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

    reg [2:0]              r_opcode;
    reg [CMD_SLOTS-1:0]     r_depends_mask;
    reg [ADDR_WIDTH-1:0]    r_src_base, r_dst_base, r_src_stride, r_dst_stride;
    reg [$clog2(MAX_ROW_LEN+1)-1:0] r_row_len;
    reg [$clog2(MAX_ROWS+1)-1:0]    r_row_count;
    reg [$clog2(MAX_BURST+1)-1:0]   r_burst_len;
    reg [ADDR_WIDTH-1:0]    r_src_depth, r_dst_depth;
    reg [DIM_BITS-1:0]      r_matrix_m, r_matrix_n, r_matrix_k;

    reg [CMD_SLOTS-1:0]     r_done_mask_latched;
    reg [$clog2(CMD_SLOTS)-1:0] r_error_tag_latched;
    reg [1:0]               r_irq_enable;
    reg [1:0]               r_irq_status;
    reg [$clog2(CMD_SLOTS)-1:0] r_last_tag;

    assign push_opcode       = r_opcode;
    assign push_depends_mask = r_depends_mask;
    assign push_row_len      = r_row_len;
    assign push_row_count    = r_row_count;
    assign push_src_base     = r_src_base;
    assign push_dst_base     = r_dst_base;
    assign push_src_stride   = r_src_stride;
    assign push_dst_stride   = r_dst_stride;
    assign push_burst_len    = r_burst_len;
    assign push_src_depth    = r_src_depth;
    assign push_dst_depth    = r_dst_depth;
    assign push_matrix_m     = r_matrix_m;
    assign push_matrix_n     = r_matrix_n;
    assign push_matrix_k     = r_matrix_k;

    assign irq = (r_irq_enable[0] && r_irq_status[0]) || (r_irq_enable[1] && r_irq_status[1]);

    wire write_fire = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            s_axi_bresp   <= 2'b00;
            push_valid    <= 1'b0;
            r_opcode        <= 3'd0;
            r_depends_mask  <= {CMD_SLOTS{1'b0}};
            r_src_base      <= {ADDR_WIDTH{1'b0}};
            r_dst_base      <= {ADDR_WIDTH{1'b0}};
            r_src_stride    <= {ADDR_WIDTH{1'b0}};
            r_dst_stride    <= {ADDR_WIDTH{1'b0}};
            r_row_len       <= {($clog2(MAX_ROW_LEN+1)){1'b0}};
            r_row_count     <= {($clog2(MAX_ROWS+1)){1'b0}};
            r_burst_len     <= {($clog2(MAX_BURST+1)){1'b0}};
            r_src_depth     <= {ADDR_WIDTH{1'b0}};
            r_dst_depth     <= {ADDR_WIDTH{1'b0}};
            r_matrix_m      <= {DIM_BITS{1'b0}};
            r_matrix_n      <= {DIM_BITS{1'b0}};
            r_matrix_k      <= {DIM_BITS{1'b0}};
            r_done_mask_latched <= {CMD_SLOTS{1'b0}};
            r_error_tag_latched <= {($clog2(CMD_SLOTS)){1'b0}};
            r_irq_enable    <= 2'b00;
            r_irq_status    <= 2'b00;
            r_last_tag      <= {($clog2(CMD_SLOTS)){1'b0}};
        end else begin
            push_valid <= 1'b0;

            if (write_fire) begin
                s_axi_awready <= 1'b1;
                s_axi_wready  <= 1'b1;
                s_axi_bvalid  <= 1'b1;
                s_axi_bresp   <= 2'b00;
                case (s_axi_awaddr)
                    REG_CTRL:       if (s_axi_wdata[0]) begin
                                        push_valid <= 1'b1;
                                        r_last_tag <= push_tag;
                                    end
                    REG_OPCODE:     if (s_axi_wstrb[0]) r_opcode       <= s_axi_wdata[2:0];
                    REG_DEPENDS:    if (s_axi_wstrb[0]) r_depends_mask <= s_axi_wdata[CMD_SLOTS-1:0];
                    REG_SRC_BASE:   if (s_axi_wstrb[0]) r_src_base     <= s_axi_wdata[ADDR_WIDTH-1:0];
                    REG_DST_BASE:   if (s_axi_wstrb[0]) r_dst_base     <= s_axi_wdata[ADDR_WIDTH-1:0];
                    REG_SRC_STRIDE: if (s_axi_wstrb[0]) r_src_stride   <= s_axi_wdata[ADDR_WIDTH-1:0];
                    REG_DST_STRIDE: if (s_axi_wstrb[0]) r_dst_stride   <= s_axi_wdata[ADDR_WIDTH-1:0];
                    REG_ROW_LEN:    if (s_axi_wstrb[0]) r_row_len      <= s_axi_wdata[$clog2(MAX_ROW_LEN+1)-1:0];
                    REG_ROW_COUNT:  if (s_axi_wstrb[0]) r_row_count    <= s_axi_wdata[$clog2(MAX_ROWS+1)-1:0];
                    REG_BURST_LEN:  if (s_axi_wstrb[0]) r_burst_len    <= s_axi_wdata[$clog2(MAX_BURST+1)-1:0];
                    REG_SRC_DEPTH:  if (s_axi_wstrb[0]) r_src_depth    <= s_axi_wdata[ADDR_WIDTH-1:0];
                    REG_DST_DEPTH:  if (s_axi_wstrb[0]) r_dst_depth    <= s_axi_wdata[ADDR_WIDTH-1:0];
                    REG_MATRIX_M:   if (s_axi_wstrb[0]) r_matrix_m     <= s_axi_wdata[DIM_BITS-1:0];
                    REG_MATRIX_N:   if (s_axi_wstrb[0]) r_matrix_n     <= s_axi_wdata[DIM_BITS-1:0];
                    REG_MATRIX_K:   if (s_axi_wstrb[0]) r_matrix_k     <= s_axi_wdata[DIM_BITS-1:0];
                    REG_DONE_MASK:  r_done_mask_latched <= r_done_mask_latched & ~s_axi_wdata[CMD_SLOTS-1:0];
                    REG_IRQ_ENABLE: if (s_axi_wstrb[0]) r_irq_enable   <= s_axi_wdata[1:0];
                    REG_IRQ_STATUS: r_irq_status <= r_irq_status & ~s_axi_wdata[1:0];
                    default: ;
                endcase
            end else begin
                s_axi_awready <= 1'b0;
                s_axi_wready  <= 1'b0;
                if (s_axi_bvalid && s_axi_bready) s_axi_bvalid <= 1'b0;
            end

            if (done_mask != {CMD_SLOTS{1'b0}}) begin
                r_done_mask_latched <= r_done_mask_latched | done_mask;
                r_irq_status[0]     <= 1'b1;
            end
            if (error) begin
                r_error_tag_latched <= error_tag;
                r_irq_status[1]     <= 1'b1;
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rresp   <= 2'b00;
            s_axi_rdata   <= 32'd0;
        end else begin
            if (s_axi_arvalid && !s_axi_rvalid) begin
                s_axi_arready <= 1'b1;
                s_axi_rvalid  <= 1'b1;
                s_axi_rresp   <= 2'b00;
                case (s_axi_araddr)
                    REG_CTRL:       s_axi_rdata <= 32'd0;
                    REG_OPCODE:     s_axi_rdata <= {29'd0, r_opcode};
                    REG_DEPENDS:    s_axi_rdata <= {{(32-CMD_SLOTS){1'b0}}, r_depends_mask};
                    REG_SRC_BASE:   s_axi_rdata <= {{(32-ADDR_WIDTH){1'b0}}, r_src_base};
                    REG_DST_BASE:   s_axi_rdata <= {{(32-ADDR_WIDTH){1'b0}}, r_dst_base};
                    REG_SRC_STRIDE: s_axi_rdata <= {{(32-ADDR_WIDTH){1'b0}}, r_src_stride};
                    REG_DST_STRIDE: s_axi_rdata <= {{(32-ADDR_WIDTH){1'b0}}, r_dst_stride};
                    REG_ROW_LEN:    s_axi_rdata <= {{(32-$clog2(MAX_ROW_LEN+1)){1'b0}}, r_row_len};
                    REG_ROW_COUNT:  s_axi_rdata <= {{(32-$clog2(MAX_ROWS+1)){1'b0}}, r_row_count};
                    REG_BURST_LEN:  s_axi_rdata <= {{(32-$clog2(MAX_BURST+1)){1'b0}}, r_burst_len};
                    REG_SRC_DEPTH:  s_axi_rdata <= {{(32-ADDR_WIDTH){1'b0}}, r_src_depth};
                    REG_DST_DEPTH:  s_axi_rdata <= {{(32-ADDR_WIDTH){1'b0}}, r_dst_depth};
                    REG_MATRIX_M:   s_axi_rdata <= {{(32-DIM_BITS){1'b0}}, r_matrix_m};
                    REG_MATRIX_N:   s_axi_rdata <= {{(32-DIM_BITS){1'b0}}, r_matrix_n};
                    REG_MATRIX_K:   s_axi_rdata <= {{(32-DIM_BITS){1'b0}}, r_matrix_k};
                    REG_PUSH_TAG:   s_axi_rdata <= {{(32-$clog2(CMD_SLOTS)){1'b0}}, r_last_tag};
                    REG_STATUS:     s_axi_rdata <= {29'd0, push_ready, error, idle};
                    REG_DONE_MASK:  s_axi_rdata <= {{(32-CMD_SLOTS){1'b0}}, r_done_mask_latched};
                    REG_ERROR_TAG:  s_axi_rdata <= {{(32-$clog2(CMD_SLOTS)){1'b0}}, r_error_tag_latched};
                    REG_IRQ_ENABLE: s_axi_rdata <= {30'd0, r_irq_enable};
                    REG_IRQ_STATUS: s_axi_rdata <= {30'd0, r_irq_status};
                    default:        s_axi_rdata <= 32'd0;
                endcase
            end else begin
                s_axi_arready <= 1'b0;
                if (s_axi_rvalid && s_axi_rready) s_axi_rvalid <= 1'b0;
            end
        end
    end

endmodule
