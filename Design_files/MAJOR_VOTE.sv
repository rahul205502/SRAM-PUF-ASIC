module MAJOR_VOTE #(
    parameter integer N = 16,
    parameter integer M = 8,
    parameter integer K = 9
) (
    input  logic         clk,
    input  logic         rstn,
    input  logic         en,
    input  logic         new_val,
    input  logic [N-1:0] D_in,
    output logic [N-1:0] D_out,
    output logic         get_val,
    output logic         valid,
    output logic         done
);
    localparam integer CW = (K < 2) ? 1 : $clog2(K+1);
    localparam integer MW = (M < 2) ? 1 : $clog2(M);

    typedef enum logic [2:0] {IDLE, REQUEST, WAIT_SAMPLE, DECIDE, FINISH} state_t;
    state_t state;
    logic [CW-1:0] ones [N];
    logic [MW-1:0] word_index;
    integer b;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state      <= IDLE;
            word_index <= '0;
            get_val    <= 1'b0;
            valid      <= 1'b0;
            done       <= 1'b0;
            D_out      <= '0;
            for (integer i=0; i<N; i=i+1) ones[i] <= '0;
        end else begin
            valid <= 1'b0;
            done  <= 1'b0;
            case (state)
                IDLE: begin
                    get_val    <= 1'b0;
                    word_index <= '0;
                    if (en) begin
                        for (integer i=0; i<N; i=i+1) ones[i] <= '0;
                        state <= REQUEST;
                    end
                end

                REQUEST: begin
                    get_val <= 1'b1;
                    state   <= WAIT_SAMPLE;
                end

                WAIT_SAMPLE: begin
                    if (new_val) begin
                        get_val <= 1'b0;
                        for (integer i=0; i<N; i=i+1)
                            if (D_in[i]) ones[i] <= ones[i] + 1'b1;
                        if (sample_last) state <= DECIDE;
                        else state <= REQUEST;
                    end
                end

                DECIDE: begin
                    // The final sample is already included in ones[].
                    for (integer i=0; i<N; i=i+1)
                        D_out[i] <= (ones[i] > (K/2));
                    valid <= 1'b1;
                    if (word_index == M-1) state <= FINISH;
                    else begin
                        word_index <= word_index + 1'b1;
                        for (integer i=0; i<N; i=i+1) ones[i] <= '0;
                        state <= REQUEST;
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

    // Counts accepted samples within the current word.
    logic [CW-1:0] sample_count;
    wire sample_last = (sample_count == K-1);

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) sample_count <= '0;
        else begin
            if (state == IDLE && en) sample_count <= '0;
            else if (state == WAIT_SAMPLE && new_val) begin
                if (sample_last) sample_count <= '0;
                else sample_count <= sample_count + 1'b1;
            end
        end
    end
endmodule
