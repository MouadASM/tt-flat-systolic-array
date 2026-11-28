
`timescale 1ns/1ps
`default_nettype none

module tb_ipsp_serial;

    parameter operand_width = 8;
    localparam num_cells         = 4;
    localparam accumulator_width = 2*operand_width + $clog2(num_cells);
    localparam max_val =  (1 << (operand_width-1)) - 1; //  127 for W = 8
    localparam min_val = -(1 << (operand_width-1));     // -128 for W = 8

    reg clk = 1'b0, rst_n = 1'b0, en = 1'b1;
    reg  signed [operand_width-1:0]     a_in = 0, b_in = 0;
    reg  signed [accumulator_width-1:0] c_in = 0;
    wire signed [operand_width-1:0]     b_out;
    wire signed [accumulator_width-1:0] c_out;

    integer errors = 0, tests = 0, i, k, a, b, c, total;
    reg [operand_width-1:0]     b_rotated;
    reg [accumulator_width-1:0] c_frozen;

    ipsp_serial #(
        .operand_width (operand_width),
        .num_cells     (num_cells)
    ) u_ipsp (
        .clk(clk), .rst_n(rst_n), .en(en),
        .a_in(a_in), .b_in(b_in), .c_in(c_in),
        .b_out(b_out), .c_out(c_out)
    );

    always #10 clk = ~clk; // 20 ns clock (50 MHz)


    task step(input integer a_v, input integer b_v, input integer c_v);
        begin
            a_in = a_v; b_in = b_v; c_in = c_v;
            repeat (operand_width) @(posedge clk);
            #1;
        end
    endtask

    task check(input integer a_v, input integer b_v, input integer c_v, input [8*24-1:0] name);
        integer expected;
        begin
            expected = c_v + a_v*b_v;
            tests = tests + 1;
            if (c_out !== expected[accumulator_width-1:0] || b_out !== b_v[operand_width-1:0]) begin
                errors = errors + 1;
                $display("FAIL %0s: %0d + %0d*%0d -> c_out = %0d (expected %0d), b_out = %0d (expected %0d)",
                         name, c_v, a_v, b_v, c_out, expected, b_out, b_v);
            end
        end
    endtask

    task expect_true(input condition, input [8*40-1:0] name);
        begin
            tests = tests + 1;
            if (!condition) begin
                errors = errors + 1;
                $display("FAIL %0s", name);
            end
        end
    endtask

    initial begin
        $dumpfile("ipsp_serial.vcd");
        $dumpvars(0, tb_ipsp_serial);

    
        rst_n = 0; @(posedge clk); @(posedge clk); #1;
        expect_true(u_ipsp.count === 0, "reset: count = 0");
        rst_n = 1;


        // basic cases
        step(3, 4, 5);
        check(3, 4, 5, "5 + 3*4");

        step(-2, 5, 0);
        check(-2, 5, 0, "-2*5");

        step(-1, -1, 0);
        check(-1, -1, 0, "-1*-1");

        // zero operands
        step(0, max_val, 7);
        check(0, max_val, 7, "a = 0");

        step(max_val, 0, -7);
        check(max_val, 0, -7, "b = 0");

        // min/max boundaries
        step(min_val, min_val, 0);
        check(min_val, min_val, 0, "min*min");

        step(min_val, max_val, 0);
        check(min_val, max_val, 0, "min*max");

        step(max_val, max_val, 0);
        check(max_val, max_val, 0, "max*max");

        step(max_val, min_val, 100);
        check(max_val, min_val, 100, "100 + max*min");

        total = 0;
        for (k = 0; k < num_cells; k = k + 1) begin
            step(min_val, min_val, total);
            check(min_val, min_val, total, "chain of 4");
            total = total + min_val*min_val;
        end

        a_in = 5; b_in = 8'b1011_0001; c_in = 0;
        @(posedge clk); #1;                                   
        b_rotated = {b_in[0], b_in[operand_width-1:1]};
        expect_true(b_out === b_rotated, "b_out rotated after 1 cycle");
        repeat (operand_width-1) @(posedge clk); #1;          
        check(5, $signed(b_in), 0, "b_out back to b");

        a_in = 7; b_in = -3; c_in = 20;
        @(posedge clk); @(posedge clk); #1;                  
        en = 0; c_frozen = c_out;
        repeat (5) @(posedge clk); #1;                        
        expect_true(c_out === c_frozen, "c_out frozen while paused");
        expect_true(u_ipsp.count === 2, "count frozen while paused");
        en = 1;
        repeat (operand_width-2) @(posedge clk); #1;
        check(7, -3, 20, "pause mid-step");

        a_in = 1; b_in = 1; c_in = 0;
        @(posedge clk); @(posedge clk); @(posedge clk); #1;   // part-way through a step
        en = 0; rst_n = 0;
        @(posedge clk); #1;
        expect_true(u_ipsp.count === 0, "reset while paused");
        rst_n = 1; en = 1;
        step(6, 7, 1); check(6, 7, 1, "first step after reset");

        for (i = 0; i < 2000; i = i + 1) begin
            a = $random % (max_val + 1);
            b = $random % (max_val + 1);
            if ($random % 4 == 0) a = min_val;
            if ($random % 4 == 0) b = min_val;
            c = $random % 1000;
            step(a, b, c); check(a, b, c, "random");
        end

        $display("------------------------------------------");
        $display("W = %0d: %0d tests, %0d errors", operand_width, tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        $finish;
    end

endmodule

`default_nettype wire
