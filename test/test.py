"""
test.py
cocotb test for tt_um_mo_systolic, driven only through the Tiny Tapeout pins.

The same protocol and checks as tb/tb_top.v, written in Python:
  - one systolic step = 8 clock cycles; the phase (0..7) is read from uio_out[3:1]
  - the host writes a for IPSP k on phase k, and b on phase num_cells
  - the result of the previous step is read from uo_out on phases 1, 2 and 3

Step-level model of the row (b moves right one IPSP per step, c moves left one per step):
    y(s) = sum over k of a_k(s - k) * b(s - 2k)

Tests:
  1. test_reset             pin states straight after reset, and the phase counter
  2. test_matrix_vector     y = A x for a banded matrix (Kung-Leiserson schedule)
  3. test_extremes          largest and smallest products in every IPSP (accumulator range)
  4. test_random_with_pauses  300 random steps with random pauses on uio_in[4]
"""

import os
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge

OPERAND_WIDTH = 8
ACCUMULATOR_WIDTH = 18
PHASES = 8                       # clock cycles per systolic step
MIN_VAL = -(1 << (OPERAND_WIDTH - 1))  # -128
MAX_VAL = (1 << (OPERAND_WIDTH - 1)) - 1  # 127


# ------------------------------------------------------------------ helpers

def num_cells(dut):
    """Number of IPSPs. Read from the RTL (hold_a holds 8 bits per IPSP). Works whether the
    top level is tt_um_mo_systolic itself (Vulkos) or the tb.v wrapper (Tiny Tapeout).
    The gate-level netlist has no such register, so fall back to NUM_CELLS (default 3)."""
    for path in (lambda: dut.hold_a, lambda: dut.user_project.hold_a):
        try:
            return len(path()) // OPERAND_WIDTH
        except AttributeError:
            pass
    return int(os.environ.get("NUM_CELLS", "3"))


def to_signed(value, bits):
    """Interpret the low `bits` bits of value as a two's-complement number."""
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >> (bits - 1) else value


def make_clock(dut):
    """20 ns clock (50 MHz). Works with cocotb 1.x (units=) and 2.x (unit=)."""
    try:
        return Clock(dut.clk, 20, unit="ns")
    except TypeError:
        return Clock(dut.clk, 20, units="ns")


async def start_and_reset(dut):
    cocotb.start_soon(make_clock(dut).start())
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


def phase_of(dut):
    return (int(dut.uio_out.value) >> 1) & 0b111


def model_y(t, a_op, b_op, n):
    """Step-level model: y(t) = sum over k of a_k(t - k) * b(t - 2k)."""
    acc = 0
    for k in range(n):
        if t - 2 * k >= 0:
            acc += a_op.get((t - k, k), 0) * b_op.get(t - 2 * k, 0)
    return to_signed(acc, ACCUMULATOR_WIDTH)


async def run_steps(dut, a_op, b_op, last_step, n, rng=None, pause_from=None):
    """Drive the operands and read the results, exactly as a host on the pins would.

    a_op[(s, k)] = a for IPSP k on step s, b_op[s] = b on step s (missing entries are 0).
    Pins are driven and sampled on falling edges, half a cycle away from the active edge.
    Returns ({step: y}, sign_errors, pauses).
    """
    y_seen = {}
    sign_errors = 0
    pauses = 0
    byte = {1: 0, 2: 0, 3: 0}
    step, prev_phase = 0, 0

    while step <= last_step:
        phase = phase_of(dut)
        if phase == 0 and prev_phase == PHASES - 1:
            step += 1

        # operands for the next step
        if phase < n:
            value = a_op.get((step + 1, phase), 0)
        elif phase == n:
            value = b_op.get(step + 1, 0)
        else:
            value = 0
        dut.ui_in.value = value & 0xFF

        # result of the previous step, one byte per phase
        if phase in byte:
            byte[phase] = int(dut.uo_out.value)
        if phase == 4 and prev_phase == 3 and step >= 1:
            y_bits = ((byte[3] & 0b11) << 16) | (byte[2] << 8) | byte[1]
            y_seen[step - 1] = to_signed(y_bits, ACCUMULATOR_WIDTH)
            # bits 7:2 of the third byte must be copies of bit 1 (sign extension)
            if (byte[3] >> 2) != (0b111111 if byte[3] & 0b10 else 0):
                sign_errors += 1

        # random pauses (uio_in[4] = 1 freezes the whole design)
        if rng is not None and pause_from is not None:
            pause = int(dut.uio_in.value) & 0x10
            if step > pause_from and step < last_step - 2 and rng.random() < 1 / 40:
                if not pause:
                    pauses += 1
                dut.uio_in.value = 0x10
            elif rng.random() < 1 / 3 or step >= last_step - 2:
                dut.uio_in.value = 0x00

        prev_phase = phase
        await FallingEdge(dut.clk)

    dut.uio_in.value = 0
    return y_seen, sign_errors, pauses


def seeded_rng():
    return random.Random(getattr(cocotb, "RANDOM_SEED", 1))


# -------------------------------------------------------------------- tests

@cocotb.test()
async def test_reset(dut):
    """After reset: outputs 0, phase 0, the right pins enabled, and the phase counts 0..7."""
    await start_and_reset(dut)

    assert int(dut.uio_oe.value) == 0b0000_1111, "uio_oe must enable uio[3:0] as outputs"
    assert int(dut.uo_out.value) == 0, "uo_out must be 0 after reset"
    assert phase_of(dut) == 0, "phase must be 0 after reset"
    assert int(dut.uio_out.value) & 1 == 1, "uio_out[0] (step start) must be 1 on phase 0"

    seen = []
    for _ in range(2 * PHASES):
        seen.append(phase_of(dut))
        await FallingEdge(dut.clk)
    assert seen == list(range(PHASES)) * 2, f"phase sequence was {seen}"
    dut._log.info("Reset state and phase counter correct")


@cocotb.test()
async def test_matrix_vector(dut):
    """y = A x for an M x M banded matrix with num_cells diagonals."""
    n = num_cells(dut)
    m_size = 6
    rng = seeded_rng()
    await start_and_reset(dut)

    # banded matrix: row m uses columns m, m-1, ..., m-(n-1)
    A = {(m, k): (rng.randint(-15, 15) if m - k >= 0 else 0)
         for m in range(m_size) for k in range(n)}
    x = [rng.randint(-15, 15) for _ in range(m_size)]

    # Kung-Leiserson schedule, shifted by 2 steps: y_m appears as y(2m + 2)
    a_op, b_op = {}, {}
    for m in range(m_size):
        b_op[2 * m + 2] = x[m]
        for k in range(n):
            a_op[(2 * m + 2 - k, k)] = A[(m, k)]

    y_seen, sign_errors, _ = await run_steps(dut, a_op, b_op, 2 * m_size + 2, n)

    errors = sign_errors
    dut._log.info(f"y = A x, {m_size}x{m_size} matrix, bandwidth {n}")
    for m in range(m_size):
        expected = sum(A[(m, k)] * x[m - k] for k in range(n) if m - k >= 0)
        got = y_seen.get(2 * m + 2)
        ok = got == expected
        errors += 0 if ok else 1
        dut._log.info(f"  y[{m}] = {got}   (A x = {expected})  {'ok' if ok else 'FAIL'}")
    assert errors == 0, f"{errors} errors in y = A x"


@cocotb.test()
async def test_extremes(dut):
    """Largest and smallest products in every IPSP at once (checks the accumulator width)."""
    n = num_cells(dut)
    await start_and_reset(dut)

    pairs = [(MIN_VAL, MIN_VAL), (MAX_VAL, MAX_VAL), (MIN_VAL, MAX_VAL),
             (MAX_VAL, MIN_VAL), (0, MIN_VAL), (-1, -1)]
    a_op, b_op = {}, {}
    s = 1
    for a, b in pairs:
        for _ in range(n + 2):   # hold each pair long enough to fill the row
            b_op[s] = b
            for k in range(n):
                a_op[(s, k)] = a
            s += 1
    last = s + n

    y_seen, sign_errors, _ = await run_steps(dut, a_op, b_op, last, n)

    errors = sign_errors
    checks = 0
    for t in range(n, last):
        checks += 1
        if y_seen.get(t) != model_y(t, a_op, b_op, n):
            errors += 1
            dut._log.error(f"step {t}: y = {y_seen.get(t)}, expected {model_y(t, a_op, b_op, n)}")
    largest = max(abs(v) for v in y_seen.values())
    dut._log.info(f"{checks} checks, largest |y| = {largest} "
                  f"(18-bit range is {-(1 << 17)} .. {(1 << 17) - 1})")
    assert errors == 0, f"{errors} errors at the extremes"


@cocotb.test()
async def test_random_with_pauses(dut):
    """300 random steps (about 1 in 8 operands forced to -128), with random pauses."""
    n = num_cells(dut)
    steps = 300
    rng = seeded_rng()
    await start_and_reset(dut)

    a_op, b_op = {}, {}
    for s in range(1, steps + 2):
        b_op[s] = MIN_VAL if rng.random() < 1 / 8 else rng.randint(-127, 127)
        for k in range(n):
            a_op[(s, k)] = MIN_VAL if rng.random() < 1 / 8 else rng.randint(-127, 127)

    y_seen, sign_errors, pauses = await run_steps(
        dut, a_op, b_op, steps, n, rng=rng, pause_from=2)

    errors = sign_errors
    checks = 0
    for t in range(n, steps):
        checks += 1
        expected = model_y(t, a_op, b_op, n)
        if y_seen.get(t) != expected:
            errors += 1
            if errors <= 10:
                dut._log.error(f"step {t}: y = {y_seen.get(t)}, expected {expected}")
    dut._log.info(f"{checks} checks, {pauses} pauses, {errors} errors")
    assert pauses > 0, "the test did not exercise the pause input"
    assert errors == 0, f"{errors} errors in the random test"
