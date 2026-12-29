// Combinational Hamming SECDED encoder.
// Output width is N + clog2(N) + 1: Hamming parity bits plus overall parity.
module ECC_ENCODER #(parameter integer N=8) (
    input  logic [N-1:0] D_in,
    output logic [N+$clog2(N):0] D_out
);
    localparam integer P = $clog2(N);
    localparam integer H = N + P;
    integer pos, data_idx, p, bit_idx;
    logic [H-1:0] code;

    always_comb begin
        code = '0;
        data_idx = 0;
        for (pos=1; pos<=H; pos=pos+1) begin
            if ((pos & (pos-1)) != 0) begin
                if (data_idx < N) code[pos-1] = D_in[data_idx];
                data_idx = data_idx + 1;
            end
        end
        for (p=0; p<P; p=p+1) begin
            code[(1<<p)-1] = 1'b0;
            for (pos=1; pos<=H; pos=pos+1)
                if ((pos & (1<<p)) != 0 && pos != (1<<p))
                    code[(1<<p)-1] = code[(1<<p)-1] ^ code[pos-1];
        end
        D_out = {^code, code};
    end
endmodule
