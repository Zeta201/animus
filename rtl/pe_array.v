module pe_array #(
    parameter ARRAY_ROWS = 4,
    parameter ARRAY_COLS = 4,
    parameter ACT_WIDTH  = 8,
    parameter WGT_WIDTH  = 8,
    parameter ACC_WIDTH  = 32
) (
    input  wire                                              clk,
    input  wire                                              rst_n,
    input  wire                                              acc_clear,
    input  wire                                              valid_in,
    input  wire signed [ARRAY_ROWS*ACT_WIDTH-1:0]             act_in_flat,
    input  wire signed [ARRAY_COLS*WGT_WIDTH-1:0]             wgt_in_flat,
    output wire signed [ARRAY_ROWS*ARRAY_COLS*ACC_WIDTH-1:0]  acc_out_flat
);

    genvar r, c;
    generate
        for (r = 0; r < ARRAY_ROWS; r = r + 1) begin : ROW
            for (c = 0; c < ARRAY_COLS; c = c + 1) begin : COL

                wire                         valid_w;
                wire signed [ACT_WIDTH-1:0]  act_w;
                wire signed [WGT_WIDTH-1:0]  wgt_w;
                wire signed [ACC_WIDTH-1:0]  acc_w;


                if (r == 0 && c == 0) begin : SRC
                    pe #(.ACT_WIDTH(ACT_WIDTH), .WGT_WIDTH(WGT_WIDTH), .ACC_WIDTH(ACC_WIDTH)) u_pe (
                        .clk       (clk),
                        .rst_n     (rst_n),
                        .acc_clear (acc_clear),
                        .valid_in  (valid_in),
                        .act_in    (act_in_flat[r*ACT_WIDTH +: ACT_WIDTH]),
                        .wgt_in    (wgt_in_flat[c*WGT_WIDTH +: WGT_WIDTH]),
                        .valid_out (valid_w),
                        .act_out   (act_w),
                        .wgt_out   (wgt_w),
                        .acc_out   (acc_w)
                    );
                end else if (r == 0) begin : SRC
                    pe #(.ACT_WIDTH(ACT_WIDTH), .WGT_WIDTH(WGT_WIDTH), .ACC_WIDTH(ACC_WIDTH)) u_pe (
                        .clk       (clk),
                        .rst_n     (rst_n),
                        .acc_clear (acc_clear),
                        .valid_in  (ROW[r].COL[c-1].valid_w),
                        .act_in    (ROW[r].COL[c-1].act_w),
                        .wgt_in    (wgt_in_flat[c*WGT_WIDTH +: WGT_WIDTH]),
                        .valid_out (valid_w),
                        .act_out   (act_w),
                        .wgt_out   (wgt_w),
                        .acc_out   (acc_w)
                    );
                end else if (c == 0) begin : SRC
                    pe #(.ACT_WIDTH(ACT_WIDTH), .WGT_WIDTH(WGT_WIDTH), .ACC_WIDTH(ACC_WIDTH)) u_pe (
                        .clk       (clk),
                        .rst_n     (rst_n),
                        .acc_clear (acc_clear),
                        .valid_in  (ROW[r-1].COL[c].valid_w),
                        .act_in    (act_in_flat[r*ACT_WIDTH +: ACT_WIDTH]),
                        .wgt_in    (ROW[r-1].COL[c].wgt_w),
                        .valid_out (valid_w),
                        .act_out   (act_w),
                        .wgt_out   (wgt_w),
                        .acc_out   (acc_w)
                    );
                end else begin : SRC
                    pe #(.ACT_WIDTH(ACT_WIDTH), .WGT_WIDTH(WGT_WIDTH), .ACC_WIDTH(ACC_WIDTH)) u_pe (
                        .clk       (clk),
                        .rst_n     (rst_n),
                        .acc_clear (acc_clear),
                        .valid_in  (ROW[r].COL[c-1].valid_w),
                        .act_in    (ROW[r].COL[c-1].act_w),
                        .wgt_in    (ROW[r-1].COL[c].wgt_w),
                        .valid_out (valid_w),
                        .act_out   (act_w),
                        .wgt_out   (wgt_w),
                        .acc_out   (acc_w)
                    );
                end

                assign acc_out_flat[(r*ARRAY_COLS+c)*ACC_WIDTH +: ACC_WIDTH] = acc_w;

            end
        end
    endgenerate

endmodule
