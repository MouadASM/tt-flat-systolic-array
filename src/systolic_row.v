
`default_nettype none

module systolic_row #(
    parameter num_cells         = 3, 
    parameter operand_width     = 8,  
    parameter accumulator_width = 18  
) (
    input wire clk,
    input wire rst_n,
    input wire en,

    // inputs
    input wire [num_cells*operand_width-1:0]  a_in, 
    input wire signed [operand_width-1:0] b_in, 
    input wire signed [accumulator_width-1:0] c_in, 

    // outputs
    output wire signed [operand_width-1:0] b_out, 
    output wire signed [accumulator_width-1:0] c_out 
);

    // wires between neighbouring IPSPs
    wire signed [operand_width-1:0] b_link [0:num_cells];
    wire signed [accumulator_width-1:0] c_link [0:num_cells];

    assign b_link[0] = b_in;
    assign c_link[num_cells] = c_in;

    
    genvar k;
    generate
        for (k = 0; k < num_cells; k = k + 1) begin : ipsp_gen
            ipsp_serial u_ipsp (
                .clk   (clk),
                .rst_n (rst_n),
                .en    (en),
                .a_in  (a_in[k*operand_width +: operand_width]), // this IPSP's matrix element
                .b_in  (b_link[k]),
                .c_in  (c_link[k+1]),
                .b_out (b_link[k+1]),
                .c_out (c_link[k])
            );
        end
    endgenerate

    assign b_out = b_link[num_cells];
    assign c_out = c_link[0];

endmodule

`default_nettype wire
