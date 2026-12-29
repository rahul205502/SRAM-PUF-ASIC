// Parallel-response PUF top. UART has deliberately been removed from the
// processor datapath; AXI reads response_data/response_valid directly.
module TOP #(
    parameter integer N=8,
    parameter integer M=8,
    parameter integer K=9,
    parameter integer SRAM_ADDR_WIDTH=(M <= 1) ? 1 : $clog2(M)
) (
    input  logic clk,
    input  logic rstn,
    input  logic start,
    input  logic [N-1:0] challenge,
    output logic [N-1:0] response_data,
    output logic response_valid,
    output logic busy,
    output logic done,

    output logic mem_req,
    output logic [SRAM_ADDR_WIDTH-1:0] mem_addr,
    input  logic mem_grant,
    input  logic [2*N-1:0] mem_rdata,
    input  logic mem_rvalid
);
    logic [N-1:0] raw_response;
    logic puf_done;
    logic [N+$clog2(N):0] ecc_response;

    PUF_TOP #(.N(N), .M(M), .K(K), .SRAM_ADDR_WIDTH(SRAM_ADDR_WIDTH)) u_puf (
        .clk(clk), .rstn(rstn), .en(start), .ch(challenge),
        .rp(raw_response), .done(puf_done),
        .mem_req(mem_req), .mem_addr(mem_addr), .mem_grant(mem_grant),
        .mem_rdata(mem_rdata), .mem_rvalid(mem_rvalid)
    );

    ECC_ENCODER #(.N(N)) u_ecc (.D_in(raw_response), .D_out(ecc_response));

    typedef enum logic [1:0] {IDLE, WAIT_PUF, LATCH_RESPONSE} state_t;
    state_t state;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= IDLE;
            response_data <= '0;
            response_valid <= 1'b0;
            busy <= 1'b0;
            done <= 1'b0;
        end else begin
            response_valid <= 1'b0;
            done <= 1'b0;
            case (state)
                IDLE: begin
                    busy <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        state <= WAIT_PUF;
                    end
                end
                WAIT_PUF: if (puf_done) state <= LATCH_RESPONSE;
                LATCH_RESPONSE: begin
                    response_data <= raw_response;
                    response_valid <= 1'b1;
                    busy <= 1'b0;
                    done <= 1'b1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
