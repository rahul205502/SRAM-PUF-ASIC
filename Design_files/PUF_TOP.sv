// PUF core with an external SRAM-controller read port.
// N is the LFSR/challenge width. SRAM data width is 2*N.
module PUF_TOP #(
    parameter integer N=8,
    parameter integer M=8,
    parameter integer K=9,
    parameter integer SRAM_ADDR_WIDTH=(M <= 1) ? 1 : $clog2(M)
) (
    input  logic clk,
    input  logic rstn,
    input  logic en,
    input  logic [N-1:0] ch,
    output logic [N-1:0] rp,
    output logic done,

    output logic mem_req,
    output logic [SRAM_ADDR_WIDTH-1:0] mem_addr,
    input  logic mem_grant,
    input  logic [2*N-1:0] mem_rdata,
    input  logic mem_rvalid
);
    logic start_vote, start_lfsr;
    logic get_val, new_val, vote_valid, vote_done, sram_done;
    logic [2*N-1:0] sram_data, vote_data, xor_data;
    logic [N-1:0] seed, gate;

    typedef enum logic [1:0] {IDLE, WAIT_VOTE, WAIT_LFSR} pstate_t;
    pstate_t state;

    SRAM_CTRL #(.N(2*N), .M(M), .K(K), .ADDR_WIDTH(SRAM_ADDR_WIDTH)) u_sram_ctrl (
        .clk(clk), .rstn(rstn), .en(start_vote), .get_val(get_val),
        .out(sram_data), .new_val(new_val), .done(sram_done),
        .mem_req(mem_req), .mem_addr(mem_addr), .mem_grant(mem_grant),
        .mem_rdata(mem_rdata), .mem_rvalid(mem_rvalid)
    );

    MAJOR_VOTE #(.N(2*N), .M(M), .K(K)) u_major_vote (
        .clk(clk), .rstn(rstn), .en(start_vote), .new_val(new_val),
        .D_in(sram_data), .D_out(vote_data), .get_val(get_val),
        .valid(vote_valid), .done(vote_done)
    );

    XOR_OP #(.N(2*N)) u_xor (
        .clk(clk), .rstn(rstn), .clear(start_vote),
        .valid(vote_valid), .D_in(vote_data), .D_out(xor_data)
    );

    assign {seed, gate} = xor_data;

    LFSR #(.N(N)) u_lfsr (
        .clk(clk), .rstn(rstn), .en(start_lfsr), .ch(ch),
        .seed_t(seed), .gate_t(gate), .rp(rp), .done(lfsr_done)
    );

    logic lfsr_done;
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= IDLE;
            start_vote <= 1'b0;
            start_lfsr <= 1'b0;
            done <= 1'b0;
        end else begin
            start_vote <= 1'b0;
            start_lfsr <= 1'b0;
            done <= 1'b0;
            case (state)
                IDLE: if (en) begin
                    start_vote <= 1'b1;
                    state <= WAIT_VOTE;
                end
                WAIT_VOTE: if (vote_done) begin
                    start_lfsr <= 1'b1;
                    state <= WAIT_LFSR;
                end
                WAIT_LFSR: if (lfsr_done) begin
                    done <= 1'b1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
