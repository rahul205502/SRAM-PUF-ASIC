module LFSR #(parameter integer N=8) (
    input  logic         clk,
    input  logic         rstn,
    input  logic         en,
    input  logic [N-1:0] ch,
    input  logic [N-1:0] seed_t,
    input  logic [N-1:0] gate_t,
    output logic [N-1:0] rp,
    output logic         done
);
    localparam integer AW = (N <= 1) ? 1 : $clog2(N);
    typedef enum logic [1:0] {IDLE, SHIFT, FINISH} state_t;
    state_t state;
    logic [N-1:0] mem, seed, gate;
    logic [AW-1:0] addr;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= IDLE; mem <= '0; seed <= '0; gate <= '0;
            addr <= '0; rp <= '0; done <= 1'b0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: if (en) begin
                    seed <= seed_t;
                    gate <= gate_t;
                    mem  <= seed_t;
                    addr <= '0;
                    state <= SHIFT;
                end
                SHIFT: begin
                    mem <= {ch[addr] ^ (^(gate & mem)), mem[N-1:1]};
                    if (addr == N-1) state <= FINISH;
                    else addr <= addr + 1'b1;
                end
                FINISH: begin
                    rp <= mem;
                    done <= 1'b1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
