module XOR_OP #(parameter integer N=32) (
    input  logic         clk,
    input  logic         rstn,
    input  logic         clear,
    input  logic         valid,
    input  logic [N-1:0] D_in,
    output logic [N-1:0] D_out
);
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn)      D_out <= '0;
        else if (clear) D_out <= '0;
        else if (valid) D_out <= D_out ^ D_in;
    end
endmodule
