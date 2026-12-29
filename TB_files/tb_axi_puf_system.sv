`timescale 1ns/1ps

// End-to-end testbench for AXI_PUF_INTERFACE + TOP + PUF datapath.
// SRAM is modelled as a synchronous read-only memory with a grant handshake
// and a two-cycle response latency.
//
// Compile this testbench with:
//   AXI_PUF_INTERFACE.sv TOP.sv PUF_TOP.sv SRAM_CTRL.sv
//   MAJOR_VOTE.sv XOR_OP.sv LFSR.sv ECC_ENCODER.sv
//
// Simulation top: tb_axi_puf_system

module tb_axi_puf_system;

    localparam integer N = 8;
    localparam integer M = 8;
    localparam integer K = 9;
    localparam integer SRAM_ADDR_WIDTH = (M <= 1) ? 1 : $clog2(M);
    localparam integer SRAM_DATA_WIDTH = 2*N;

    reg clk;
    reg rstn;

    // AXI4-Lite write address channel
    reg  [5:0]  s_axi_awaddr;
    reg         s_axi_awvalid;
    wire        s_axi_awready;

    // AXI4-Lite write data channel
    reg  [31:0] s_axi_wdata;
    reg  [3:0]  s_axi_wstrb;
    reg         s_axi_wvalid;
    wire        s_axi_wready;

    // AXI4-Lite write response channel
    wire [1:0]  s_axi_bresp;
    wire        s_axi_bvalid;
    reg         s_axi_bready;

    // AXI4-Lite read address channel
    reg  [5:0]  s_axi_araddr;
    reg         s_axi_arvalid;
    wire        s_axi_arready;

    // AXI4-Lite read data channel
    wire [31:0] s_axi_rdata;
    wire [1:0]  s_axi_rresp;
    wire        s_axi_rvalid;
    reg         s_axi_rready;

    // PUF-to-SRAM-controller interface
    wire                         mem_req;
    wire [SRAM_ADDR_WIDTH-1:0]   mem_addr;
    reg                          mem_grant;
    reg  [SRAM_DATA_WIDTH-1:0]   mem_rdata;
    reg                          mem_rvalid;

    integer accepted_reads;
    integer response_count;
    integer timeout_count;
    integer i;

    reg [31:0] read_value;
    reg [7:0]  response_value;

    // Simple SRAM contents: deterministic values, one word per address.
    reg [SRAM_DATA_WIDTH-1:0] sram_mem [0:M-1];

    // SRAM response model state.
    reg                         read_pending;
    reg [SRAM_ADDR_WIDTH-1:0]   saved_addr;
    integer                     response_delay;

    AXI_PUF_INTERFACE #(
        .N(N),
        .M(M),
        .K(K),
        .SRAM_ADDR_WIDTH(SRAM_ADDR_WIDTH)
    ) dut (
        .s_axi_aclk    (clk),
        .s_axi_aresetn (rstn),

        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),

        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),

        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),

        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),

        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready),

        .mem_req       (mem_req),
        .mem_addr      (mem_addr),
        .mem_grant     (mem_grant),
        .mem_rdata     (mem_rdata),
        .mem_rvalid    (mem_rvalid)
    );

    // 100 MHz clock
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // Deterministic SRAM model. Grant a request immediately, then return
    // the corresponding data two clocks later.
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            mem_grant     <= 1'b0;
            mem_rvalid    <= 1'b0;
            mem_rdata     <= {SRAM_DATA_WIDTH{1'b0}};
            read_pending  <= 1'b0;
            saved_addr    <= {SRAM_ADDR_WIDTH{1'b0}};
            response_delay <= 0;
            accepted_reads <= 0;
        end else begin
            mem_grant  <= 1'b0;
            mem_rvalid <= 1'b0;

            if (mem_req && !read_pending) begin
                mem_grant      <= 1'b1;
                read_pending   <= 1'b1;
                saved_addr     <= mem_addr;
                response_delay <= 2;
                accepted_reads <= accepted_reads + 1;
            end else if (read_pending) begin
                if (response_delay > 1) begin
                    response_delay <= response_delay - 1;
                end else begin
                    mem_rdata      <= sram_mem[saved_addr];
                    mem_rvalid     <= 1'b1;
                    read_pending   <= 1'b0;
                    response_delay <= 0;
                end
            end
        end
    end

    // AXI write task. AW and W are intentionally driven independently to
    // verify that the slave accepts the channels arriving in separate cycles.
    task axi_write;
        input [5:0]  address;
        input [31:0] data;
        input [3:0]  strobe;
        begin
            // Address phase
            @(negedge clk);
            s_axi_awaddr  = address;
            s_axi_awvalid = 1'b1;
            while (s_axi_awready !== 1'b1) @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            s_axi_awvalid = 1'b0;

            // Deliberately insert a gap before the write-data phase.
            repeat (2) @(negedge clk);
            s_axi_wdata  = data;
            s_axi_wstrb  = strobe;
            s_axi_wvalid = 1'b1;
            while (s_axi_wready !== 1'b1) @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            s_axi_wvalid = 1'b0;

            // Accept write response.
            s_axi_bready = 1'b1;
            while (s_axi_bvalid !== 1'b1) @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            s_axi_bready = 1'b0;

            if (s_axi_bresp !== 2'b00)
                $display("ERROR: BRESP not OKAY for address %h", address);
        end
    endtask

    // AXI read task.
    task axi_read;
        input  [5:0] address;
        output [31:0] data;
        begin
            @(negedge clk);
            s_axi_araddr  = address;
            s_axi_arvalid = 1'b1;
            while (s_axi_arready !== 1'b1) @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            s_axi_arvalid = 1'b0;

            // Add a small R-channel backpressure interval.
            repeat (2) @(negedge clk);
            s_axi_rready = 1'b1;
            while (s_axi_rvalid !== 1'b1) @(negedge clk);
            data = s_axi_rdata;
            if (s_axi_rresp !== 2'b00)
                $display("ERROR: RRESP not OKAY for address %h", address);
            @(posedge clk);
            @(negedge clk);
            s_axi_rready = 1'b0;
        end
    endtask

    initial begin
        // Initial values
        rstn          = 1'b0;
        s_axi_awaddr  = 0;
        s_axi_awvalid = 0;
        s_axi_wdata   = 0;
        s_axi_wstrb   = 4'hF;
        s_axi_wvalid  = 0;
        s_axi_bready  = 0;
        s_axi_araddr  = 0;
        s_axi_arvalid = 0;
        s_axi_rready  = 0;
        accepted_reads = 0;

        // SRAM test pattern. Each address has a distinct 16-bit word.
        sram_mem[0] = 16'hA55A;
        sram_mem[1] = 16'h3CC3;
        sram_mem[2] = 16'h0FF0;
        sram_mem[3] = 16'h432A;

        repeat (5) @(negedge clk);
        rstn = 1'b1;
        repeat (3) @(negedge clk);

        $display("--------------------------------------------------");
        $display("Starting AXI4-Lite + SRAM-PUF system test");
        $display("N=%0d M=%0d K=%0d", N, M, K);
        $display("--------------------------------------------------");

        // Program challenge.
        axi_write(6'h08, 32'h000000A5, 4'hF);
        axi_read (6'h08, read_value);
        if (read_value[7:0] !== 8'hA5) begin
            $display("FAIL: challenge register mismatch: %h", read_value);
            $finish;
        end
        $display("PASS: challenge register readback = %h", read_value);

        // Start PUF processing.
        axi_write(6'h00, 32'h00000001, 4'h1);
        $display("INFO: PUF start command issued");

        // Poll STATUS.DONE (bit 1). Include a finite timeout.
        timeout_count = 0;
        read_value = 0;
        while ((read_value[1] !== 1'b1) && (timeout_count < 2000)) begin
            axi_read(6'h04, read_value);
            timeout_count = timeout_count + 1;
        end

        if (timeout_count >= 2000) begin
            $display("FAIL: timeout waiting for PUF DONE");
            $display("      mem_req=%b mem_addr=%h reads=%0d", mem_req, mem_addr, accepted_reads);
            $display("      internal busy=%b core_done=%b", dut.core_busy, dut.core_done);
            $finish;
        end

        $display("PASS: PUF DONE observed after %0d status reads", timeout_count);

        // Read response register.
        axi_read(6'h0C, read_value);
        response_value = read_value[7:0];

        if ((^response_value) === 1'bx) begin
            $display("FAIL: response contains X/Z: %h", response_value);
            $finish;
        end

        // For this setup, each of M words should be read K times.
        if (accepted_reads != M*K) begin
            $display("FAIL: expected %0d SRAM reads, observed %0d", M*K, accepted_reads);
            $finish;
        end

        $display("PASS: SRAM read count = %0d (M*K)", accepted_reads);
        $display("PASS: response register = 0x%02h", response_value);

        // Clear sticky DONE.
        axi_write(6'h04, 32'h00000002, 4'h1);
        axi_read(6'h04, read_value);
        if (read_value[1] !== 1'b0) begin
            $display("FAIL: DONE sticky bit did not clear");
            $finish;
        end
        $display("PASS: DONE sticky bit cleared");

        $display("--------------------------------------------------");
        $display("ALL TESTS COMPLETED");
        $display("--------------------------------------------------");
        $finish;
    end

    // Global watchdog
    initial begin
        #200000;
        $display("FAIL: global simulation watchdog expired");
        $finish;
    end

    initial begin
        $dumpfile("tb_axi_puf_system.vcd");
        $dumpvars(0, tb_axi_puf_system);
    end

endmodule
