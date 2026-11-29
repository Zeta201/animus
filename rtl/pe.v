module pe #(
    parameter ACT_WIDTH = 8,
    parameter WGT_WIDTH = 8,
    parameter ACC_WIDTH = 32
) (
    input  wire                         clk,
    input  wire                         rst_n,
    input  wire                         acc_clear,
    input  wire                         valid_in,
    input  wire signed [ACT_WIDTH-1:0]  act_in,
    input  wire signed [WGT_WIDTH-1:0]  wgt_in,

    output reg                          valid_out,
    output reg  signed [ACT_WIDTH-1:0]  act_out,
    output reg  signed [WGT_WIDTH-1:0]  wgt_out,
    output reg  signed [ACC_WIDTH-1:0]  acc_out
);

    wire signed [ACT_WIDTH+WGT_WIDTH-1:0] product = act_in * wgt_in;

    generate
        if (ACC_WIDTH < ACT_WIDTH + WGT_WIDTH) begin : PARAM_CHECK
            pe_requires_ACC_WIDTH_to_be_at_least_ACT_WIDTH_plus_WGT_WIDTH violation();
        end
    endgenerate

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_out <= 1'b0;
            act_out   <= {ACT_WIDTH{1'b0}};
            wgt_out   <= {WGT_WIDTH{1'b0}};
            acc_out   <= {ACC_WIDTH{1'b0}};
        end else begin
            valid_out <= valid_in;
            act_out   <= act_in;
            wgt_out   <= wgt_in;

            if (acc_clear)
                acc_out <= {ACC_WIDTH{1'b0}};
            else if (valid_in)
                acc_out <= acc_out + {{(ACC_WIDTH-ACT_WIDTH-WGT_WIDTH){product[ACT_WIDTH+WGT_WIDTH-1]}}, product};
        end
    end

endmodule
