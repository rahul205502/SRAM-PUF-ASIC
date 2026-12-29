// AXI4-Lite slave wrapper for TOP.
// Register map (32-bit):
// 0x00 CONTROL: bit0=START (write-one pulse)
// 0x04 STATUS : bit0=BUSY, bit1=DONE sticky (write 1 to clear bit1)
// 0x08 CHALLENGE: low N bits
// 0x0C RESPONSE: low N bits, valid after DONE
//
// SRAM interface is a separate native request/grant/response port. It is NOT
// carried over AXI4-Lite. Connect it to an arbiter/adapter on the SoC SRAM bus.
module AXI_PUF_INTERFACE #(
    parameter integer N=8,
    parameter integer M=8,
    parameter integer K=9,
    parameter integer SRAM_ADDR_WIDTH=(M <= 1) ? 1 : $clog2(M)
) (
    input  logic s_axi_aclk,
    input  logic s_axi_aresetn,
    input  logic [5:0] s_axi_awaddr,
    input  logic s_axi_awvalid,
    output logic s_axi_awready,
    input  logic [31:0] s_axi_wdata,
    input  logic [3:0] s_axi_wstrb,
    input  logic s_axi_wvalid,
    output logic s_axi_wready,
    output logic [1:0] s_axi_bresp,
    output logic s_axi_bvalid,
    input  logic s_axi_bready,
    input  logic [5:0] s_axi_araddr,
    input  logic s_axi_arvalid,
    output logic s_axi_arready,
    output logic [31:0] s_axi_rdata,
    output logic [1:0] s_axi_rresp,
    output logic s_axi_rvalid,
    input  logic s_axi_rready,

    output logic mem_req,
    output logic [SRAM_ADDR_WIDTH-1:0] mem_addr,
    input  logic mem_grant,
    input  logic [2*N-1:0] mem_rdata,
    input  logic mem_rvalid
);
    logic [N-1:0] challenge_reg, response_data;
    logic start_pulse, core_busy, core_done, done_sticky;
    logic [5:0] awaddr_hold;
    logic aw_pending, w_pending;
    logic [31:0] wdata_hold;
    logic [3:0] wstrb_hold;

    TOP #(.N(N), .M(M), .K(K), .SRAM_ADDR_WIDTH(SRAM_ADDR_WIDTH)) u_top (
        .clk(s_axi_aclk), .rstn(s_axi_aresetn), .start(start_pulse),
        .challenge(challenge_reg), .response_data(response_data),
        .response_valid(), .busy(core_busy), .done(core_done),
        .mem_req(mem_req), .mem_addr(mem_addr), .mem_grant(mem_grant),
        .mem_rdata(mem_rdata), .mem_rvalid(mem_rvalid)
    );

    assign s_axi_bresp = 2'b00;
    assign s_axi_rresp = 2'b00;
    // Combinational READY means a transfer is captured only on VALID && READY.
    assign s_axi_awready = !aw_pending && !s_axi_bvalid;
    assign s_axi_wready  = !w_pending  && !s_axi_bvalid;
    assign s_axi_arready = !s_axi_rvalid;

    // Single-outstanding write channel; AW and W may arrive in either order.
    //integer i;
    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            s_axi_bvalid <= 1'b0; aw_pending <= 1'b0; w_pending <= 1'b0;
            awaddr_hold <= '0; wdata_hold <= '0; wstrb_hold <= '0;
            challenge_reg <= '0; start_pulse <= 1'b0; done_sticky <= 1'b0;
        end else begin
            start_pulse <= 1'b0;

            if (s_axi_awvalid && s_axi_awready) begin
                awaddr_hold <= s_axi_awaddr;
                aw_pending <= 1'b1;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                wdata_hold <= s_axi_wdata;
                wstrb_hold <= s_axi_wstrb;
                w_pending <= 1'b1;
            end

            if (aw_pending && w_pending && !s_axi_bvalid) begin
                case (awaddr_hold[5:2])
                    4'h0: if (wstrb_hold[0] && wdata_hold[0] && !core_busy)
                              start_pulse <= 1'b1;
                    4'h1: if (wstrb_hold[0] && wdata_hold[1])
                              done_sticky <= 1'b0;
                    4'h2: for (int i=0; i<N; i=i+1)
                              if (wstrb_hold[i/8])
                                  challenge_reg[i] <= wdata_hold[i];
                    default: ;
                endcase
                aw_pending <= 1'b0;
                w_pending <= 1'b0;
                s_axi_bvalid <= 1'b1;
            end
            if (s_axi_bvalid && s_axi_bready) s_axi_bvalid <= 1'b0;
            if (core_done) done_sticky <= 1'b1;
        end
    end

    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rdata <= '0;
        end else begin
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rvalid <= 1'b1;
                case (s_axi_araddr[5:2])
                    4'h0: s_axi_rdata <= 32'h0;
                    4'h1: s_axi_rdata <= {30'b0, done_sticky, core_busy};
                    4'h2: s_axi_rdata <= {{(32-N){1'b0}}, challenge_reg};
                    4'h3: s_axi_rdata <= {{(32-N){1'b0}}, response_data};
                    default: s_axi_rdata <= 32'h0;
                endcase
            end
            if (s_axi_rvalid && s_axi_rready) s_axi_rvalid <= 1'b0;
        end
    end
endmodule
