// Banked memory with two independent single cycle registered read ports that can access different banks in parallel, where a same bank same cycle conflict stalls the losing port for one cycle rather than dropping its request.
module banked_memory #(
    parameter DATA_WIDTH    = 8,
    parameter NUM_BANKS     = 4,
    parameter BANK_DEPTH    = 64,
    parameter BANK_SEL_BITS = (NUM_BANKS > 1) ? $clog2(NUM_BANKS) : 1,
    parameter LOCAL_BITS    = (BANK_DEPTH > 1) ? $clog2(BANK_DEPTH) : 1,
    parameter ADDR_WIDTH    = BANK_SEL_BITS + LOCAL_BITS
) (
    input  wire                  clk,
    input  wire                  rst_n,

    input  wire                  p0_en,
    input  wire                  p0_we,
    input  wire [ADDR_WIDTH-1:0] p0_addr,
    input  wire [DATA_WIDTH-1:0] p0_wr_data,
    output reg  [DATA_WIDTH-1:0] p0_rd_data,
    output reg                   p0_rd_valid,
    output reg                   p0_stall,

    input  wire                  p1_en,
    input  wire                  p1_we,
    input  wire [ADDR_WIDTH-1:0] p1_addr,
    input  wire [DATA_WIDTH-1:0] p1_wr_data,
    output reg  [DATA_WIDTH-1:0] p1_rd_data,
    output reg                   p1_rd_valid,
    output reg                   p1_stall,

    output reg                   error
);

    generate
        if (DATA_WIDTH < 1) begin : PARAM_CHECK_DATA_WIDTH
            banked_memory_requires_DATA_WIDTH_to_be_at_least_1 violation();
        end
        if (NUM_BANKS < 1) begin : PARAM_CHECK_NUM_BANKS
            banked_memory_requires_NUM_BANKS_to_be_at_least_1 violation();
        end
        if (BANK_DEPTH < 1) begin : PARAM_CHECK_BANK_DEPTH
            banked_memory_requires_BANK_DEPTH_to_be_at_least_1 violation();
        end
    endgenerate

    reg [DATA_WIDTH-1:0] mem [0:NUM_BANKS-1][0:BANK_DEPTH-1];

    wire [BANK_SEL_BITS-1:0] p0_bank  = p0_addr[ADDR_WIDTH-1:LOCAL_BITS];
    wire [LOCAL_BITS-1:0]    p0_local = p0_addr[LOCAL_BITS-1:0];
    wire [BANK_SEL_BITS-1:0] p1_bank  = p1_addr[ADDR_WIDTH-1:LOCAL_BITS];
    wire [LOCAL_BITS-1:0]    p1_local = p1_addr[LOCAL_BITS-1:0];

    wire p0_addr_valid = (p0_bank < NUM_BANKS) && (p0_local < BANK_DEPTH);
    wire p1_addr_valid = (p1_bank < NUM_BANKS) && (p1_local < BANK_DEPTH);

    wire conflict = p0_en && p1_en && (p0_bank == p1_bank);
    wire arb_grant_a, arb_grant_b;

    memory_arbiter u_arbiter (
        .clk     (clk),
        .rst_n   (rst_n),
        .req_a   (conflict),
        .req_b   (conflict),
        .grant_a (arb_grant_a),
        .grant_b (arb_grant_b)
    );

    wire p0_proceed = p0_en && p0_addr_valid && (!conflict || arb_grant_a);
    wire p1_proceed = p1_en && p1_addr_valid && (!conflict || arb_grant_b);

    always @(posedge clk) begin
        if (p0_proceed && p0_we) mem[p0_bank][p0_local] <= p0_wr_data;
        if (p1_proceed && p1_we) mem[p1_bank][p1_local] <= p1_wr_data;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            p0_rd_data  <= {DATA_WIDTH{1'b0}};
            p0_rd_valid <= 1'b0;
            p0_stall    <= 1'b0;
            p1_rd_data  <= {DATA_WIDTH{1'b0}};
            p1_rd_valid <= 1'b0;
            p1_stall    <= 1'b0;
            error       <= 1'b0;
        end else begin
            p0_rd_valid <= p0_proceed && !p0_we;
            p1_rd_valid <= p1_proceed && !p1_we;
            p0_stall    <= p0_en && conflict && !arb_grant_a;
            p1_stall    <= p1_en && conflict && !arb_grant_b;
            error       <= (p0_en && !p0_addr_valid) || (p1_en && !p1_addr_valid);
            if (p0_proceed && !p0_we) p0_rd_data <= mem[p0_bank][p0_local];
            if (p1_proceed && !p1_we) p1_rd_data <= mem[p1_bank][p1_local];
        end
    end

endmodule
