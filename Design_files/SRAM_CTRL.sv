// External SRAM read sequencer.
// Protocol: assert mem_req/address until mem_grant; then wait for mem_rvalid.
// One accepted read is generated for every MAJOR_VOTE get_val request.
module SRAM_CTRL #(
    parameter integer N = 16,       // SRAM data width (PUF_TOP uses 2*N)
    parameter integer M = 8,        // number of SRAM words used
    parameter integer K = 9,        // repeated reads per word
    parameter integer ADDR_WIDTH = (M <= 1) ? 1 : $clog2(M)
) (
    input  logic                  clk,
    input  logic                  rstn,
    input  logic                  en,
    input  logic                  get_val,
    output logic [N-1:0]          out,
    output logic                  new_val,
    output logic                  done,

    output logic                  mem_req,
    output logic [ADDR_WIDTH-1:0] mem_addr,
    input  logic                  mem_grant,
    input  logic [N-1:0]          mem_rdata,
    input  logic                  mem_rvalid
);
    localparam integer K_W = (K <= 1) ? 1 : $clog2(K);
    localparam integer M_W = (M <= 1) ? 1 : $clog2(M);

    typedef enum logic [1:0] {IDLE, ISSUE, WAIT_DATA, FINISH} state_t;
    state_t state;
    logic [K_W-1:0] sample_count;
    logic [M_W-1:0] word_count;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state        <= IDLE;
            sample_count <= '0;
            word_count   <= '0;
            mem_req      <= 1'b0;
            mem_addr     <= '0;
            out          <= '0;
            new_val      <= 1'b0;
            done         <= 1'b0;
        end else begin
            new_val <= 1'b0;
            done    <= 1'b0;

            case (state)
                IDLE: begin
                    mem_req      <= 1'b0;
                    sample_count <= '0;
                    word_count   <= '0;
                    if (en) begin
                        mem_addr <= '0;
                        state    <= ISSUE;
                    end
                end

                ISSUE: begin
                    if (get_val) begin
                        mem_req <= 1'b1;
                        state   <= WAIT_DATA;
                    end
                end

                WAIT_DATA: begin
                    if (mem_req && mem_grant) begin
                        mem_req <= 1'b0;
                    end
                    if (mem_rvalid) begin
                        out     <= mem_rdata;
                        new_val <= 1'b1;
                        if (sample_count == K-1) begin
                            sample_count <= '0;
                            if (word_count == M-1) begin
                                state <= FINISH;
                            end else begin
                                word_count <= word_count + 1'b1;
                                mem_addr   <= mem_addr + 1'b1;
                                state      <= ISSUE;
                            end
                        end else begin
                            sample_count <= sample_count + 1'b1;
                            state        <= ISSUE;
                        end
                    end
                end

                FINISH: begin
                    done  <= 1'b1;
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule
