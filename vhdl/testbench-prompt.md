# House rules for generated VHDL testbenches

This file is the instruction set `<leader>vg` hands to Claude, after the design
source and the port-derived skeleton. Edit it freely; it is re-read every run.
Per-project additions (e.g. the assignment text saying what the circuit must do)
go in a CLAUDE.md in the project root -- Claude reads that on its own.

## Toolchain

- NVC 1.23, VHDL-2008 (`--std=2008 --relaxed`). The same sources are also opened
  in Questa FSE, so write plain standard VHDL-2008: nothing NVC-specific, and no
  OSVVM / UVVM / VUnit unless the design itself already uses them.
- An assertion of severity `error` or `failure` stops the simulation and fails
  the run; the editor turns it into a quickfix entry on that line. So put each
  check on its own `assert`, at the line where that property is checked.

## Structure (keep the skeleton's shape)

- Entity `<name>_tb` with no ports, `architecture sim of <name>_tb`.
- DUT labelled `dut`, direct instantiation `entity work.<name>`.
- If the entity has more than one architecture, instantiate each one explicitly
  (`entity work.<name>(<arch>)`, labels `dut_<arch>`), give each its own output
  signals, and check every one against the same expected values.
- Clock: `clk <= not clk after CLK_PERIOD / 2 when not sim_done;`. The run ends
  by `sim_done <= true;` followed by `wait;` -- never by a stop time. Without a
  clock the stimulus process just ends in `wait;`.
- Apply reset first, with the right polarity (`rst_n`, `resetn`, `nrst` are
  active low), held for a few clock cycles.
- Header comment: one line on what the DUT is meant to do, then a short list of
  what the testbench checks.

## Stimulus and checking

- Always self-checking: every output that matters is compared against an
  expected value. Never a "look at the waveform" testbench.
- Expected values come from what the design is *meant* to do -- its name, port
  names, comments, and any spec in CLAUDE.md -- written as an independent
  reference model in the testbench (a function, or a few lines of behavioural
  code). Never derive them by copying the RTL: a model that mirrors the RTL can
  only ever agree with it.
- Combinational logic: if the inputs total 12 bits or fewer, sweep every
  combination. Otherwise use directed corner cases (all zeros, all ones,
  min/max, one-hot, boundaries) plus about 200 pseudo-random vectors from
  `ieee.math_real.uniform` with fixed seeds.
- Sequential logic: change inputs on the falling edge (or a quarter period after
  the rising edge) and check registered outputs after the next rising edge, so
  nothing races the clock in the same delta. Check the reset value, then normal
  operation, then whichever of hold / enable / wrap / overflow / back-to-back
  cases apply. For FSMs, cover every state and every transition, and reset from
  a non-initial state.
- Latches and other level-sensitive logic: check both transparent and holding
  phases, including input changes while the enable is inactive.
- Assertion messages state the inputs, the expected value and the actual value,
  e.g. `"y: a=" & to_string(a) & " b=" & to_string(b) & " expected " &
  to_string(exp) & " got " & to_string(y)`. Use `to_hstring` for vectors whose
  width is a multiple of 4.
- Wrap repeated drive-and-check steps in a procedure local to the stimulus
  process.
- Count checks and finish with
  `report "<name>_tb: all " & integer'image(n) & " checks passed" severity note;`.

## Style

- Lower-case keywords, 2-space indent, `=>` aligned in port maps -- as in the
  skeleton. Comments only where the intent isn't obvious from the code.
- Keep the DUT's port types: BIT ports get BIT signals (VHDL-2008 has
  `rising_edge` for BIT). Don't add type conversions the design doesn't need.

## Working method

- Write the testbench file, then run the verification command. Fix testbench
  mistakes until it compiles, elaborates and runs to the final report.
- If a check fails and you are confident the testbench is right, the DUT has a
  bug: keep the check as it is (don't weaken it to match the DUT), and add a
  `-- SUSPECTED DUT BUG: ...` line to the header explaining what is wrong.
- Never modify any file other than the testbench.
- Final reply: at most three short lines -- what is covered, and whether it
  passed (or the suspected DUT bug).
