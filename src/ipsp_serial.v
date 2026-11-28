
`default_nettype none

module ipsp_serial #(
    parameter operand_width = 8, 
    parameter num_cells = 4, 
    parameter accumulator_width = 2*operand_width + $clog2(num_cells) 
) (
    input wire clk,
    input wire rst_n,
    input wire en,   

    // inputs 
    input wire signed [operand_width-1:0] a_in, // matrix element from above
    input wire signed [operand_width-1:0] b_in, // vector element from the left
    input wire signed [accumulator_width-1:0] c_in, // partial sum from the right-hand IPSP

    // outputs
    output wire signed [operand_width-1:0] b_out, // to the right-hand IPSP
    output wire signed [accumulator_width-1:0] c_out  // to the left-hand IPSP (valid at the end of a step)
);

    localparam product_width = 2*operand_width; 
    localparam count_width = $clog2(operand_width); // counts 0 .. W-1
    localparam last_bit = operand_width - 1;
    localparam [count_width-1:0] last_count = last_bit[count_width-1:0]; 

    // IPSP registers
    reg signed [operand_width-1:0] r_b;       
    reg signed [accumulator_width-1:0] r_c;       
    reg signed [product_width-1:0] r_a_shift; 
    reg [count_width-1:0] count;    

    wire load = (count == 0); 

    wire signed [product_width-1:0] a_ext = {{operand_width{a_in[last_bit]}}, a_in};


    wire b_bit = load ? b_in[0] : r_b[0];
    wire signed [product_width-1:0] a_now = load ? a_ext : r_a_shift;
    wire signed [product_width-1:0] partial = b_bit ? a_now : {product_width{1'b0}};


    wire signed [accumulator_width-1:0] partial_ext = {{(accumulator_width-product_width){partial[product_width-1]}}, partial};

    wire signed [accumulator_width-1:0] c_start = load ? c_in : r_c;
    wire signed [accumulator_width-1:0] c_next  = (count == last_count) ? c_start - partial_ext : c_start + partial_ext;

    wire gated_clk;
`ifdef SYNTHESIS
    sky130_fd_sc_hd__dlclkp_1 u_clock_gate (.CLK(clk), .GATE(en), .GCLK(gated_clk));
`else
    reg en_latched; 
    /* verilator lint_off LATCH */
    always @(clk or en) if (!clk) en_latched = en; // intentional latch: model of the clock-gate cell
    /* verilator lint_on LATCH */
    assign gated_clk = clk & en_latched;
`endif

    always @(posedge clk) begin
        if (!rst_n)
            count <= {count_width{1'b0}};
        else if (en)
            count <= (count == last_count) ? {count_width{1'b0}} : count + 1'b1;
    end

    always @(posedge gated_clk) begin
        r_b       <= load ? {b_in[0], b_in[operand_width-1:1]} : {r_b[0], r_b[operand_width-1:1]};
        r_c       <= c_next;
        r_a_shift <= {a_now[product_width-2:0], 1'b0};
    end

    assign b_out = r_b;
    assign c_out = r_c; 

endmodule

`default_nettype wire
