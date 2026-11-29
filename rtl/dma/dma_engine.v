// instantiates several dma_channel engines sharing one arbitrated external memory port while each channel keeps its own private destination port, since channels typically target different on chip memories and only contend for the shared external side
module dma_engine #(
    parameter NUM_CHANNELS = 2,
    parameter DATA_WIDTH   = 8,
    parameter ADDR_WIDTH   = 16,
    parameter MAX_ROW_LEN  = 256,
    parameter MAX_ROWS     = 64,
    parameter MAX_BURST    = 32
) (
    input  wire clk,
    input  wire rst_n,

    input  wire [NUM_CHANNELS-1:0] start,
    input  wire [NUM_CHANNELS*$clog2(MAX_ROW_LEN+1)-1:0] row_len_flat,
    input  wire [NUM_CHANNELS*$clog2(MAX_ROWS+1)-1:0]    row_count_flat,
    input  wire [NUM_CHANNELS*ADDR_WIDTH-1:0] src_base_flat,
    input  wire [NUM_CHANNELS*ADDR_WIDTH-1:0] dst_base_flat,
    input  wire [NUM_CHANNELS*ADDR_WIDTH-1:0] src_stride_flat,
    input  wire [NUM_CHANNELS*ADDR_WIDTH-1:0] dst_stride_flat,
    input  wire [NUM_CHANNELS*$clog2(MAX_BURST+1)-1:0] burst_len_flat,
    input  wire [NUM_CHANNELS*ADDR_WIDTH-1:0] src_depth_flat,
    input  wire [NUM_CHANNELS*ADDR_WIDTH-1:0] dst_depth_flat,

    output wire [NUM_CHANNELS-1:0] busy,
    output wire [NUM_CHANNELS-1:0] done,
    output wire [NUM_CHANNELS-1:0] error,
    output wire [NUM_CHANNELS*3-1:0] error_code_flat,

    output wire                   src_en,
    output wire [ADDR_WIDTH-1:0]  src_addr,
    input  wire [DATA_WIDTH-1:0]  src_rd_data,
    input  wire                   src_rd_valid,

    output wire [NUM_CHANNELS-1:0] dst_en,
    output wire [NUM_CHANNELS-1:0] dst_we,
    output wire [NUM_CHANNELS*ADDR_WIDTH-1:0] dst_addr_flat,
    output wire [NUM_CHANNELS*DATA_WIDTH-1:0] dst_wr_data_flat
);

    localparam ROW_LEN_BITS = $clog2(MAX_ROW_LEN + 1);
    localparam ROWS_BITS    = $clog2(MAX_ROWS + 1);
    localparam BURST_BITS   = $clog2(MAX_BURST + 1);

    generate
        if (NUM_CHANNELS < 1) begin : PARAM_CHECK_NUM_CHANNELS
            dma_engine_requires_NUM_CHANNELS_to_be_at_least_1 violation();
        end
    endgenerate

    wire [NUM_CHANNELS-1:0] bus_req;
    wire [NUM_CHANNELS-1:0] bus_gnt;

    dma_arbiter #(.NUM_REQ(NUM_CHANNELS)) u_arbiter (
        .clk   (clk),
        .rst_n (rst_n),
        .req   (bus_req),
        .grant (bus_gnt)
    );

    wire [NUM_CHANNELS-1:0] ch_src_en;
    wire [NUM_CHANNELS*ADDR_WIDTH-1:0] ch_src_addr_flat;

    genvar c;
    generate
        for (c = 0; c < NUM_CHANNELS; c = c + 1) begin : CHANNELS
            dma_channel #(
                .DATA_WIDTH  (DATA_WIDTH),
                .ADDR_WIDTH  (ADDR_WIDTH),
                .MAX_ROW_LEN (MAX_ROW_LEN),
                .MAX_ROWS    (MAX_ROWS),
                .MAX_BURST   (MAX_BURST)
            ) u_channel (
                .clk        (clk),
                .rst_n      (rst_n),
                .start      (start[c]),
                .row_len    (row_len_flat[(c+1)*ROW_LEN_BITS-1 -: ROW_LEN_BITS]),
                .row_count  (row_count_flat[(c+1)*ROWS_BITS-1 -: ROWS_BITS]),
                .src_base   (src_base_flat[(c+1)*ADDR_WIDTH-1 -: ADDR_WIDTH]),
                .dst_base   (dst_base_flat[(c+1)*ADDR_WIDTH-1 -: ADDR_WIDTH]),
                .src_stride (src_stride_flat[(c+1)*ADDR_WIDTH-1 -: ADDR_WIDTH]),
                .dst_stride (dst_stride_flat[(c+1)*ADDR_WIDTH-1 -: ADDR_WIDTH]),
                .burst_len  (burst_len_flat[(c+1)*BURST_BITS-1 -: BURST_BITS]),
                .src_depth  (src_depth_flat[(c+1)*ADDR_WIDTH-1 -: ADDR_WIDTH]),
                .dst_depth  (dst_depth_flat[(c+1)*ADDR_WIDTH-1 -: ADDR_WIDTH]),
                .busy       (busy[c]),
                .done       (done[c]),
                .error      (error[c]),
                .error_code (error_code_flat[(c+1)*3-1 -: 3]),
                .bus_req    (bus_req[c]),
                .bus_gnt    (bus_gnt[c]),
                .src_en     (ch_src_en[c]),
                .src_addr   (ch_src_addr_flat[(c+1)*ADDR_WIDTH-1 -: ADDR_WIDTH]),
                .src_rd_data(src_rd_data),
                .src_rd_valid(src_rd_valid),
                .dst_en     (dst_en[c]),
                .dst_we     (dst_we[c]),
                .dst_addr   (dst_addr_flat[(c+1)*ADDR_WIDTH-1 -: ADDR_WIDTH]),
                .dst_wr_data(dst_wr_data_flat[(c+1)*DATA_WIDTH-1 -: DATA_WIDTH])
            );
        end
    endgenerate

    reg src_en_r;
    reg [ADDR_WIDTH-1:0] src_addr_r;
    integer i;
    always @(*) begin
        src_en_r   = 1'b0;
        src_addr_r = {ADDR_WIDTH{1'b0}};
        for (i = 0; i < NUM_CHANNELS; i = i + 1) begin
            if (ch_src_en[i]) begin
                src_en_r   = 1'b1;
                src_addr_r = ch_src_addr_flat[(i+1)*ADDR_WIDTH-1 -: ADDR_WIDTH];
            end
        end
    end

    assign src_en   = src_en_r;
    assign src_addr = src_addr_r;

endmodule
