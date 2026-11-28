## How it works

A linear systolic array of three 8-bit inner-product step processors (IPSPs) that computes y = A·x for a banded matrix A with three diagonals (tridiagonal), streamed in one row at a time (Kung-Leiserson schedule).

Each IPSP computes c_out = c_in + a × b with a shift-and-add multiplier: one adder, one bit of b per clock cycle, so one systolic step takes 8 clock cycles (the top bit of b is subtracted, for two's complement). The vector element b moves one IPSP to the right per step and the partial sums c move one IPSP to the left; the result leaves IPSP 0. A clock-gating cell in each IPSP implements pause.

Because the tile has only 8 input and 8 output pins, a controller moves the data one byte per cycle. The step phase (0 to 7) is shown on uio[3:1], and uio[0] is 1 on phase 0.

- During step s the host writes the operands for step s+1 on ui_in: phase 0, 1, 2 = a for IPSP 0, 1, 2; phase 3 = b.
- The 18-bit result of step s is sent on uo_out during step s+1: phase 1 = bits 7:0, phase 2 = bits 15:8, phase 3 = bits 17:16 sign-extended to 8 bits.
- uio[4] = 1 pauses the whole design.

## How to test

1. Hold rst_n low for a few clock cycles, then raise it (ena = 1). The phase on uio[3:1] starts counting 0 to 7.
2. On each phase, drive ui_in with the operand listed above, and read uo_out on phases 1 to 3.
3. Results are signed 18-bit integers; for a banded matrix, row m of y = A·x appears at step 2m + 2.

The cocotb tests in test/test.py do exactly this, including a 6 × 6 tridiagonal y = A·x, extreme values and random data with pauses.

## External hardware

None. A microcontroller (for example the Tiny Tapeout demo board's) drives the inputs and reads the outputs.
