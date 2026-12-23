# APB Protocol-Based Peripheral Design and Verification

An educational 32-bit timer peripheral with an APB3-style slave interface, register-mapped control, one-shot/periodic countdown, sticky status and interrupt output.

## Design overview

```text
APB master (PSEL, PENABLE, PADDR, PWRITE, PWDATA)
                         |
                         v
              SETUP request capture
                 + ACCESS FSM
                         |
                Register decode
             /      |      |      \
           CTRL    LOAD   COUNT   STATUS --> IRQ mask --> irq
                         |
                    Countdown
```

The slave captures the address, direction and write data in SETUP (PSEL=1, PENABLE=0). During ACCESS (PSEL=1, PENABLE=1), PREADY indicates completion with no added wait states. Invalid addresses, misaligned byte offsets and writes to COUNT assert PSLVERR without updating a register. Read data and errors are valid in ACCESS; legal back-to-back transactions are supported. The RTL uses active-low asynchronous reset. APB4 byte strobes, protection bits, clock-domain crossings and physical chip validation are outside the project scope.

## Register map

The PADDR port is an 8-bit byte offset; PWDATA and PRDATA are 32 bits.

| Offset | Register | Access | Reset | Description |
|---|---|---|---|---|
| 0x00 | CTRL | R/W | 0 | Bit 0: enable; bit 1: periodic; bit 2: interrupt enable. Other bits read zero. |
| 0x04 | LOAD | R/W | 0 | Countdown reload value |
| 0x08 | COUNT | R/O | 0 | Current countdown |
| 0x0C | STATUS | R/W1C | 0 | Bit 0: sticky expiration; write 1 to clear |

### Timer behavior

- Write LOAD, then write CTRL with bit 0 set to start and load COUNT. Any CTRL write with enable set reloads COUNT; a CTRL write with enable clear stops counting.
- COUNT decrements each subsequent PCLK when enabled. A count of 1 (or 0) expires on the next tick.
- One-shot mode stops with COUNT=0 and clears the enable bit. Periodic mode reloads from LOAD.
- STATUS remains set after expiration until software writes 1 to bit 0. IRQ = STATUS[0] AND CTRL[2]. A concurrent expiration takes priority over a STATUS clear.
- LOAD writes update the future reload value, not the current countdown. If a LOAD write coincides with periodic expiration, that reload uses the previous LOAD.
- A CTRL write takes priority over the timer tick for that clock edge.

Example register sequence for a one-shot interrupt: write 12 to LOAD, write 5 (binary 101) to CTRL, wait for irq, read STATUS/COUNT, then write 1 to STATUS to clear the interrupt.

## Files

- `rtl/apb_timer.v`: synthesizable APB FSM, register interface and timer
- `tb/apb_timer_tb.v`: self-checking testbench with APB read/write tasks and timeout
- `Makefile`: simulation and cleanup targets
- `.github/workflows/test.yml`: GitHub Actions simulation workflow

## Run and inspect the waveform

Install Icarus Verilog. In the project directory (including PowerShell on Windows if iverilog is on PATH):

```sh
iverilog -g2012 -Wall -s apb_timer_tb -o sim.out rtl/apb_timer.v tb/apb_timer_tb.v
vvp sim.out
```

Alternatively, run `make test` on a system with Make. The testbench checks reset, back-to-back transfers, valid register accesses, invalid addresses, unaligned access, rejected read-only writes, countdown, one-shot/periodic mode, sticky status, interrupt masking and clearing, and zero-load behavior. On success it prints `ALL TESTS PASSED`; an assertion failure or timeout exits nonzero.

```sh
gtkwave apb_timer.vcd
```

Suggested signals: PCLK, PRESETn, PSEL, PENABLE, PREADY, PADDR, PWRITE, PWDATA, PRDATA, PSLVERR, irq, dut.state, dut.count_value and dut.expired.

## Scope and validation

This RTL and testbench are a new implementation of the APB timer described in the project specification. The register addresses and detailed one-shot/periodic semantics are design choices for this implementation. An HDL simulator was not installed in the packaging environment; run the tests locally or via GitHub Actions before claiming successful HDL simulation. This is not a taped-out or silicon-validated IP.
