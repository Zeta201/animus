// round robin arbiter for any number of requesters, generalizing memory_arbiter.v beyond two so several DMA channels can share one external memory port fairly
module dma_arbiter #(
    parameter NUM_REQ  = 4,
    parameter PTR_BITS = (NUM_REQ > 1) ? $clog2(NUM_REQ) : 1
) (
    input  wire                clk,
    input  wire                rst_n,
    input  wire [NUM_REQ-1:0]  req,
    output wire [NUM_REQ-1:0]  grant
);

    generate
        if (NUM_REQ < 1) begin : PARAM_CHECK_NUM_REQ
            dma_arbiter_requires_NUM_REQ_to_be_at_least_1 violation();
        end
    endgenerate

    function automatic [NUM_REQ-1:0] f_grant;
        input [NUM_REQ-1:0]  r;
        input [PTR_BITS-1:0] p;
        integer i;
        integer idx;
        reg found;
        begin
            f_grant = {NUM_REQ{1'b0}};
            found = 1'b0;
            for (i = 0; i < NUM_REQ; i = i + 1) begin
                idx = p + i;
                if (idx >= NUM_REQ) idx = idx - NUM_REQ;
                if (!found && r[idx]) begin
                    f_grant[idx] = 1'b1;
                    found = 1'b1;
                end
            end
        end
    endfunction

    function automatic [PTR_BITS-1:0] f_grant_index;
        input [NUM_REQ-1:0] g;
        integer i;
        begin
            f_grant_index = {PTR_BITS{1'b0}};
            for (i = 0; i < NUM_REQ; i = i + 1) begin
                if (g[i]) f_grant_index = i[PTR_BITS-1:0];
            end
        end
    endfunction

    reg [PTR_BITS-1:0] prio_ptr;

    assign grant = f_grant(req, prio_ptr);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prio_ptr <= {PTR_BITS{1'b0}};
        end else if (grant != {NUM_REQ{1'b0}}) begin
            prio_ptr <= (f_grant_index(grant) == NUM_REQ - 1) ? {PTR_BITS{1'b0}} : f_grant_index(grant) + 1'b1;
        end
    end

endmodule
