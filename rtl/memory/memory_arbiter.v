// Combinational grant for two requesters sharing one resource, alternating the winner on every cycle both request at once so neither starves.
module memory_arbiter (
    input  wire clk,
    input  wire rst_n,
    input  wire req_a,
    input  wire req_b,
    output wire grant_a,
    output wire grant_b
);

    reg priority_b;

    wire both_request = req_a && req_b;

    assign grant_a = req_a && !(both_request && priority_b);
    assign grant_b = req_b && !(both_request && !priority_b);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) priority_b <= 1'b0;
        else if (both_request) priority_b <= !priority_b;
    end

endmodule
