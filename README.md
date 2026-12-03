# ANIMUS

ANIMUS is a custom AI accelerator built from scratch in Verilog. It's a systolic-array matrix multiplication engine with its own on-chip memory system, DMA engine, hardware command processor, and an AXI4 / AXI4-Lite host interface, all the way up to a single chip-level top module with two external ports: one AXI4-Lite control port and one shared AXI4 data port.

This is an independent, ongoing hardware architecture project. The long-term goal is to close some of the architectural distance between a from-scratch accelerator design and established GPU architectures on specific AI workloads, starting with dense GEMM and working toward transformer-relevant operations. That goal is years of work away. What exists right now is a functionally complete, simulation-verified RTL pipeline for INT8 GEMM: compute array, memory hierarchy, DMA, command scheduling, and host interface, all integrated into one chip and exercised end to end in Icarus Verilog. Nothing here has been synthesized, placed on an FPGA, or taped out. Every claim in this document is backed by RTL that exists in this repository and a testbench that runs against it.

## Project Overview

ANIMUS tiles an M×N×K GEMM across a 2D systolic array of INT8 multiply-accumulate processing elements, using an output-stationary dataflow: each PE keeps its own INT32 accumulator while activations and weights stream through in a skewed pattern. A tiling controller (`gemm_controller`) handles matrix dimensions larger than the physical array by breaking them into array-sized tiles and K-sized chunks, double buffering the next tile's data while the current tile computes.

Above the compute core sits a full data-movement and control stack: banked, dual-ported on-chip memory for activations and weights, a generic DMA engine that moves data between external memory and that on-chip memory, a hardware command processor that accepts a small instruction set and tracks dependencies between commands, and an AXI4-Lite register interface so a host CPU can drive the whole chip without touching any internal signal directly. The chip-level module, `animus_top`, wires all of this together and exposes exactly two ports to the outside world.

Everything described here has been verified in RTL simulation with Icarus Verilog, including a full external-memory-to-external-memory round trip: load real activation and weight data from a simulated external memory, compute the GEMM, and store the result back to a different region of that same memory, driven entirely through the AXI4-Lite port. No FPGA or ASIC work has started.

## Key Features

- Parameterized processing element (`pe.v`): signed INT8 × INT8 multiply, INT32 accumulate, one-cycle pipeline per PE.
- 2D systolic PE array (`pe_array.v`), 4×4 by default, with activations skewed row-wise and weights skewed column-wise.
- Tile feeder (`tile_feeder.v`) that loads one M×K / K×N tile and streams it into the array with the correct skew timing.
- Tiled GEMM controller (`gemm_controller.v`) that handles matrix dimensions larger than the physical array, tiling M, N, and K and double buffering the next tile while the current one computes.
- Banked, dual-ported on-chip memory (`banked_memory.v`) for activations and weights, with bank-conflict stalling instead of dropped requests.
- Ping-pong double buffering (`double_buffer.v`) so the loader can prefetch the next tile while the array consumes the current one.
- A small round-robin memory arbiter (`memory_arbiter.v`) and its N-way generalization (`dma_arbiter.v`).
- A generic strided DMA channel (`dma_channel.v`) and an N-channel arbitrated DMA engine (`dma_engine.v`).
- A hardware command processor (`command_processor.v`) with a 4-slot scoreboard, dependency tracking between commands, and concurrent dispatch to independent resources.
- An AXI4-Lite register interface (`axi4lite_slave_regs.v`) exposing the full command interface plus status, interrupt, and error registers.
- AXI4 read and write bridges (`axi4_read_bridge.v`, `axi4_write_bridge.v`) and an AXI4 interconnect (`axi4_interconnect.v`) that lets multiple DMA channels share one external memory port.
- A chip-level top module (`animus_top.v`) exposing only an AXI4-Lite control port and one AXI4 data port, with every internal wire verified through a host-driven, external-memory-to-external-memory test.

## Architecture

### System Architecture

```mermaid
graph TB
    Host["Host / Software"]

    subgraph CHIP["animus_top"]
        REGS["axi4lite_slave_regs<br/>AXI4-Lite register file"]
        CMD["command_processor<br/>4-slot scoreboard"]

        subgraph DMA["DMA channels"]
            DMA0["dma_channel (activations)"]
            DMA1["dma_channel (weights)"]
            DMA2["dma_channel (store)"]
        end

        RB0["axi4_read_bridge (act)"]
        RB1["axi4_read_bridge (wgt)"]
        WB0["axi4_write_bridge (store)"]
        XBAR["axi4_interconnect<br/>2 read masters, 1 write master"]

        IN_ACT["gemm_input_adapter (act)"]
        IN_WGT["gemm_input_adapter (wgt)"]
        OUT_ADP["gemm_output_adapter"]

        subgraph GEMM["gemm_controller"]
            BANKACT["banked_memory (activations)"]
            BANKWGT["banked_memory (weights)"]
            DBUFACT["double_buffer (act)"]
            DBUFWGT["double_buffer (wgt)"]
            FEEDER["tile_feeder"]
            ARRAY["pe_array (4x4 systolic)"]
            OUTSRAM["output_sram"]
        end
    end

    EXTMEM[("External memory\n(one AXI4 slave)")]

    Host <-->|AXI4-Lite| REGS
    REGS -.->|irq| Host
    REGS <-->|push command / status, done_mask, error, tag| CMD
    CMD <-->|start + config / busy, done, error| DMA0
    CMD <-->|start + config / busy, done, error| DMA1
    CMD <-->|start + config / busy, done, error| DMA2
    CMD <-->|start, matrix_m/n/k / busy, done, error| GEMM

    XBAR <-->|one AXI4 port| EXTMEM
    XBAR -->|read data, src| RB0 --> DMA0
    XBAR -->|read data, src| RB1 --> DMA1
    DMA2 -->|write data, dst| WB0 --> XBAR

    DMA0 -->|dst, fire and forget| IN_ACT -->|ext_act_req| BANKACT
    DMA1 -->|dst, fire and forget| IN_WGT -->|ext_wgt_req| BANKWGT
    BANKACT -.->|ext_act_stall| IN_ACT
    BANKWGT -.->|ext_wgt_stall| IN_WGT

    OUTSRAM -->|c_rd data| OUT_ADP --> DMA2

    BANKACT --> DBUFACT --> FEEDER
    BANKWGT --> DBUFWGT --> FEEDER
    FEEDER --> ARRAY --> OUTSRAM
```

Solid single-headed arrows follow the direction data actually moves (an activation or weight load's payload flows from external memory toward the compute array; a store's payload flows the other way). Double-headed arrows are control interfaces that carry different signals in each direction (start/configuration one way, busy/done/error or status the other way). Dotted arrows are single-bit backpressure or interrupt signals, not data.

`animus_top` has exactly two external interfaces: the AXI4-Lite control port a host writes commands through, and the single AXI4 data port every DMA channel's traffic is arbitrated onto. Nothing else is exposed at the chip boundary. The three `dma_channel` instances do not arbitrate against each other: each has its own dedicated read bridge or write bridge, so the only shared resource is the AXI4 port behind `axi4_interconnect`. `dma_channel`'s own `bus_req`/`bus_gnt` arbitration port (used by `dma_engine.v`) is tied off in `animus_top`, since nothing here contends for it.

### Data Flow

```mermaid
flowchart LR
    subgraph EXTMEM["External memory (one AXI4 slave)"]
        EXT1[("activation region")]
        EXT2[("weight region")]
        EXT3[("output region")]
    end

    EXT1 --> XBAR[axi4_interconnect]
    EXT2 --> XBAR
    XBAR --> RB0[axi4_read_bridge act] --> DMA0[dma_channel act]
    XBAR --> RB1[axi4_read_bridge wgt] --> DMA1[dma_channel wgt]
    DMA0 -->|retrying write| INADP0[gemm_input_adapter] --> BANK0[banked_memory act]
    DMA1 -->|retrying write| INADP1[gemm_input_adapter] --> BANK1[banked_memory wgt]

    BANK0 --> DBUF0[double_buffer act] --> FEED[tile_feeder]
    BANK1 --> DBUF1[double_buffer wgt] --> FEED
    FEED --> ARR[pe_array systolic compute]
    ARR --> OSR[output_sram]

    OSR -->|c_rd data| OUTADP[gemm_output_adapter] --> DMA2[dma_channel store]
    DMA2 -->|write| WB0[axi4_write_bridge] --> XBAR
    XBAR --> EXT3
```

Activations and weights each take their own path from external memory into `gemm_controller`'s banked memory, through a read bridge and a retrying write adapter. The result takes the reverse path out: the output adapter turns `gemm_controller`'s row/column-indexed read port into a flat address a DMA channel can walk, and a write bridge carries it back to external memory. The three regions shown are not three separate memories, they are three address ranges inside the one external memory `axi4_interconnect` arbitrates every DMA channel onto; which address ranges a host actually uses is a software convention, not something the RTL enforces.

### Command Execution Flow

```mermaid
sequenceDiagram
    participant Host
    participant Regs as axi4lite_slave_regs
    participant CP as command_processor
    participant Res as DMA channel / gemm_controller

    Host->>Regs: stage opcode, operands, depends_mask
    Host->>Regs: write CTRL (push strobe)
    Regs->>CP: push_valid + operand fields
    CP->>CP: assign tag (combinational), occupy scoreboard slot
    Regs->>Regs: latch tag into r_last_tag at the same commit edge
    Host->>Regs: read PUSH_TAG
    Regs->>Host: r_last_tag value

    loop every cycle
        CP->>CP: check depends_mask against completed tags
    end

    CP->>Res: start (once ready and dependencies met)
    Res->>CP: busy / done / error
    CP->>Regs: done_mask bit set, error_tag if applicable
    Regs->>Host: IRQ asserted (if enabled)
    Host->>Regs: read STATUS / DONE_MASK, write 1 to clear
```

Independent commands, such as the activation and weight loads, dispatch concurrently because they target different resources. A command with a dependency mask only dispatches once every tag it names has completed. The done-mask register is a separate latch from the scoreboard's own completion tracking, so the host must explicitly clear a tag's bit before that tag number is reused for a new command, otherwise a later command can read back a stale completion that belonged to an earlier one. This is a real hazard that showed up during bring-up, not a theoretical one, and it is why the host software always pushes a dependent command's whole graph before waiting on any of it.

## Hardware Components

| Component | Responsibility | Source |
|---|---|---|
| `pe` | One systolic cell: signed multiply, INT32 accumulate, one-cycle pipeline | [`rtl/pe.v`](rtl/pe.v) |
| `pe_array` | 2D grid of `pe` instances with row/column skew wiring | [`rtl/pe_array.v`](rtl/pe_array.v) |
| `tile_feeder` | Loads one tile's activations/weights and streams them into the array with the skew the systolic dataflow needs | [`rtl/buffers/tile_feeder.v`](rtl/buffers/tile_feeder.v) |
| `gemm_controller` | Tiles M, N, K across the array, drives the double buffers, feeder, and array, and owns the activation/weight banked memory and output SRAM | [`rtl/controller/gemm_controller.v`](rtl/controller/gemm_controller.v) |
| `gemm_input_adapter` | Turns a DMA channel's fire-and-forget writes into the stall/retry protocol `gemm_controller`'s external write port requires | [`rtl/controller/gemm_input_adapter.v`](rtl/controller/gemm_input_adapter.v) |
| `gemm_output_adapter` | Turns `gemm_controller`'s row/column-indexed result read port into a flat address a DMA channel can walk | [`rtl/controller/gemm_output_adapter.v`](rtl/controller/gemm_output_adapter.v) |
| `banked_memory` | Dual-ported, multi-bank SRAM with per-cycle bank-conflict stalling | [`rtl/memory/banked_memory.v`](rtl/memory/banked_memory.v) |
| `memory_arbiter` | Two-requester round-robin grant used inside `banked_memory` | [`rtl/memory/memory_arbiter.v`](rtl/memory/memory_arbiter.v) |
| `double_buffer` | Ping-pong tile buffer: writes go to the inactive side, reads come from the active side, swap deferred while a read is in flight | [`rtl/memory/double_buffer.v`](rtl/memory/double_buffer.v) |
| `request_fifo` | Generic valid/ready FIFO used to absorb backpressure at several points (host write path, DMA adapters, write bridge) | [`rtl/memory/request_fifo.v`](rtl/memory/request_fifo.v) |
| `activation_sram`, `weight_sram`, `output_sram`, `accumulator_sram` | Simple single-port SRAM primitives from the earliest development phase. `output_sram` is instantiated inside `gemm_controller`; the other three are standalone, independently tested, and used as stand-in memories by some earlier-generation testbenches, not by `animus_top` | [`rtl/memory/`](rtl/memory/) |
| `dma_channel` | Strided copy engine between a generic source and destination port, configurable row length, row count, stride, burst grouping | [`rtl/dma/dma_channel.v`](rtl/dma/dma_channel.v) |
| `dma_arbiter` | N-way round-robin arbiter, generalizes `memory_arbiter` | [`rtl/dma/dma_arbiter.v`](rtl/dma/dma_arbiter.v) |
| `dma_engine` | Generic N-channel DMA wrapper sharing one arbitrated external port. Verified standalone; `animus_top` instantiates three `dma_channel`s directly instead of using this wrapper | [`rtl/dma/dma_engine.v`](rtl/dma/dma_engine.v) |
| `command_processor` | 4-slot command scoreboard, dependency tracking, dispatch to three DMA-style resources and one GEMM resource | [`rtl/command/command_processor.v`](rtl/command/command_processor.v) |
| `axi4lite_slave_regs` | AXI4-Lite register file exposing the command push interface, status, done mask, error tag, and interrupt registers | [`rtl/host/axi4lite_slave_regs.v`](rtl/host/axi4lite_slave_regs.v) |
| `axi4_read_bridge` / `axi4_write_bridge` | Adapt `dma_channel`'s generic memory ports to single-beat AXI4 transactions | [`rtl/host/axi4_read_bridge.v`](rtl/host/axi4_read_bridge.v), [`rtl/host/axi4_write_bridge.v`](rtl/host/axi4_write_bridge.v) |
| `axi4_interconnect` | Arbitrates any number of AXI4 read and write masters onto one shared AXI4 slave port | [`rtl/host/axi4_interconnect.v`](rtl/host/axi4_interconnect.v) |
| `animus_top` | The whole chip: register file, command processor, three DMA channels, both GEMM adapters, the interconnect, and `gemm_controller`, wired into one module with two external ports | [`rtl/top/animus_top.v`](rtl/top/animus_top.v) |

## Execution Flow

1. Host writes command operands (opcode, addresses, strides, dependency mask, matrix dimensions) into the staging registers, then writes `CTRL` to push the command.
2. `command_processor` assigns a scoreboard slot and tag, and dispatches `LOAD_ACTIVATIONS` / `LOAD_WEIGHTS` as soon as their dependencies (if any) are met.
3. The corresponding `dma_channel` reads from external memory through its AXI4 read bridge and writes into `gemm_controller`'s banked memory through `gemm_input_adapter`.
4. `gemm_controller` double buffers the next tile from banked memory while the current tile streams through `tile_feeder` into the array.
5. The systolic array computes the tile, accumulating INT32 partial sums locally in each PE.
6. Results are collected into `gemm_controller`'s internal `output_sram`.
7. Once `EXECUTE_GEMM` completes, a `STORE_OUTPUT` command reads the result through `gemm_output_adapter` and a `dma_channel`, then writes it back to external memory through an AXI4 write bridge.
8. Completion is reported through the done-mask register and, if enabled, an interrupt. Errors from any resource are captured with the tag that caused them.

One step is only partially connected: `dma_channel`'s destination port has no backpressure signal, so a `STORE_OUTPUT` command's completion means every element was handed to the write bridge's FIFO, not that the FIFO has finished draining it to external memory. The chip-level testbench accounts for this by waiting for the write bridge to go idle before checking memory contents; a real host driving this chip through software would need the same discipline, since the host interface does not currently expose a drain-complete signal.

## Repository Structure

```
rtl/
  pe.v                        PE: INT8 MAC, INT32 accumulate
  pe_array.v                  2D systolic array
  buffers/
    tile_feeder.v              Tile load + skewed streaming
  controller/
    gemm_controller.v          M/N/K tiling, double buffering, compute orchestration
    gemm_input_adapter.v       DMA write -> stall/retry adapter
    gemm_output_adapter.v      Flat address -> row/col read adapter
  memory/
    banked_memory.v            Dual-port banked SRAM
    memory_arbiter.v           2-way round robin
    double_buffer.v            Ping-pong tile buffer
    request_fifo.v             Generic backpressure FIFO
    activation_sram.v / weight_sram.v / output_sram.v / accumulator_sram.v
  dma/
    dma_channel.v               Strided copy engine
    dma_arbiter.v                N-way round robin
    dma_engine.v                 N-channel DMA wrapper (standalone)
  command/
    command_processor.v         Command scoreboard + dispatch
  host/
    axi4lite_slave_regs.v       AXI4-Lite register file
    axi4_read_bridge.v          AXI4 read adapter
    axi4_write_bridge.v         AXI4 write adapter
    axi4_interconnect.v         Multi-master AXI4 arbitration
  top/
    animus_top.v                 Chip-level integration

tb/
  unit/                         One testbench per module, mock dependencies
  integration/                  Multi-module and full-chip testbenches
  reference/
    axi4_slave_mem.v             Simulation-only AXI4 slave memory model
    gemm_reference.py            Independent Python GEMM reference, generates tiled_gemm_tb.v

Makefile                        Build and regression targets
.github/workflows/regression.yml CI: runs the full regression on every push and PR to main
```

Build artifacts (`build/`), simulation logs, and the Python bytecode cache are gitignored and not part of the tracked structure.

## Supported Configuration

`animus_top`'s own default parameterization:

| Parameter | Default | Meaning |
|---|---|---|
| `ARRAY_ROWS` / `ARRAY_COLS` | 4 / 4 | Systolic array dimensions |
| `ACT_WIDTH` / `WGT_WIDTH` | 8 / 8 | Activation / weight data width (signed) |
| `ACC_WIDTH` | 32 | Accumulator width (signed) |
| `K_MAX` | 16 | K elements the array consumes in one streaming pass |
| `MAX_M` / `MAX_N` / `MAX_K` | 16 / 16 / 32 | Largest matrix dimensions `gemm_controller` will tile |
| `NUM_BANKS` | 4 | Banks per activation/weight memory |
| `WR_FIFO_DEPTH` | 4 | Depth of the internal host-write and adapter FIFOs |
| `CMD_SLOTS` | 4 | Command scoreboard depth |
| `ADDR_WIDTH` | 12 | On-chip DMA/command address width (covers activation, weight, and output address spaces) |
| `MAX_ROW_LEN` / `MAX_ROWS` | 32 / 32 | Largest DMA transfer shape |
| `MAX_BURST` | 8 | DMA burst grouping before yielding the shared bus |
| `HOST_ADDR_WIDTH` | 8 | AXI4-Lite register address width |
| `AXI_ADDR_WIDTH` / `AXI_DATA_WIDTH` | 32 / 32 | External AXI4 data port widths |

Every number above is a Verilog parameter, not a hardwired constant; each module can be instantiated with different values, and most are exercised at other sizes in their own unit tests (for example `pe_param_tb.v` sweeps `pe`'s widths, and `tiled_gemm_tb.v` runs `gemm_controller` at array-smaller, array-sized, and multi-tile matrix shapes). The table above is what `animus_top` actually uses, and what the chip-level test exercises.

Matrix shapes actually run against `gemm_controller` and checked against an independent Python reference (`tb/reference/gemm_reference.py`) include 1×1×1, 2×2×2, 4×4×4, 5×5×5, 6×5×7, 8×8×16, 9×11×13, 7×6×9, and 4×4×40 (three K tiles), plus fixed positive, negative, mixed-sign, and INT8-extreme-value cases. The chip-level test (`animus_top_tb.v`) runs a 2×2×2 GEMM with real data staged through a single shared external memory model.

## Verification and Testing

Every module has a dedicated testbench, and the chip is exercised at increasing levels of integration: unit tests for individual modules, integration tests that wire several modules together with mock or stand-in dependencies, and one full-chip test that drives `animus_top` through nothing but its AXI4-Lite port.

Run the whole suite:

```sh
make regression
```

Run a single test:

```sh
make pe_tb
make animus_top_tb
```

Clean build artifacts:

```sh
make clean
```

Each test target compiles with Icarus Verilog (`iverilog -g2012`) and runs with `vvp`; a target fails if its log contains `CHECK(S) FAILED`. The full list of targets is in the `Makefile`. As of this branch, `make regression` runs 33 targets covering, in order of integration depth: the PE and systolic array, the tile feeder, the GEMM controller against the Python reference, every on-chip memory primitive, the memory arbiter and bandwidth/overlap measurements, the DMA channel and arbiter, the command processor (standalone and against real DMA/GEMM hardware), the AXI4-Lite register file and AXI4 bridges, and the full chip.

The chip-level test (`tb/integration/animus_top_tb.v`) is the most end-to-end check: it pre-loads a real activation matrix and a real weight matrix into two regions of one simulated external memory, issues `LOAD_ACTIVATIONS`, `LOAD_WEIGHTS`, `CONFIGURE_GEMM`, and `EXECUTE_GEMM` purely through AXI4-Lite register writes, verifies the computed result against the known matrix product, then issues `STORE_OUTPUT` and checks that the result lands correctly in a third region of that same external memory. There is no direct wire access to `gemm_controller`, any DMA channel, or any adapter anywhere in that test.

CI (`.github/workflows/regression.yml`) runs `make clean && make regression` on every push and pull request to `main`; branch protection on `main` requires it to pass before merging.

Known verification limits:

- Everything is verified in Icarus Verilog simulation only. No synthesis, timing, FPGA, or ASIC validation has been done on any of this RTL.
- `tb/reference/axi4_slave_mem.v` is a behavioral, simulation-only AXI4 slave model used to stand in for external memory in testbenches. It is not synthesizable RTL and is not part of the chip.
- The write bridge's drain-completion gap described in Execution Flow is accounted for in the testbench, not solved in hardware.
- `gemm_input_adapter`'s and `axi4_write_bridge`'s `overflow` outputs are not wired to anything the host can observe in `animus_top`; a write queue that cannot keep up is not currently reported.

## Performance

All numbers below are RTL simulation cycle counts from this repository's own testbenches, measured at the 4×4 array default. They describe relative behavior inside the simulated design, not clock frequency, real throughput, or any hardware measurement, since no synthesis or hardware run has happened yet.

From `tb/integration/pe_array_benchmark_tb.v`, the baseline for the current 4×4 array, 16 MACs per cycle at peak. This is the reference point future array sizes (8×8, 16×16, 32×32) get compared against:

| Case | Cycles | Achieved MACs/cycle | Utilization vs. peak |
|---|---|---|---|
| 4×4×4 | 134 | 0.477 | 29.8% |
| 4×4×16 | 434 | 0.589 | 36.8% |
| 16×16×16 | 4049 | 1.011 | 63.1% |
| 32×32×32 | 29825 | 1.098 | 68.6% |
| 64×64×64 | 232385 | 1.128 | 70.5% |

Utilization climbs with problem size for the same reason overlap does below: a 4×4×4 GEMM is mostly pipeline fill and drain with nothing to hide it behind, while a 64×64×64 GEMM spends most of its cycles with tiling and K-chunk prefetch genuinely overlapping array execution.

From `tb/integration/gemm_overlap_tb.v`, measuring load/compute overlap at the 4×4 array default:

| Case | Total cycles | Loader active | Array busy | Overlap vs. full tile window |
|---|---|---|---|---|
| 4×4×4 (single tile, nothing to prefetch) | 134 | 48 | 10 | 2% |
| 8×8×4 (4 output tiles) | 389 | 192 | 40 | 44% |
| 4×4×40 (3 K chunks) | 774 | 480 | 58 | 50% |
| 8×8×40 (4 tiles × 3 K chunks) | 2691 | 1920 | 232 | 67% |

Overlap increases with problem size because there is more to prefetch while the current tile is still computing. The single-tile case has nothing to prefetch, so overlap is near zero by construction, not a defect.

From `tb/integration/memory_bandwidth_tb.v`: two ports on independent banks of `banked_memory` sustain one access per cycle each with zero stalls; forcing both ports onto the same bank every cycle halves each port's effective throughput to one access every two cycles, exactly as the stall-on-conflict design predicts.

No FPGA or ASIC performance figures exist. There is no area, power, or maximum clock frequency data, because nothing has been synthesized.

## Current Status and Roadmap

Implemented and verified in simulation:

- Generation 0: PE, systolic array, tile feeder, GEMM controller, output handling, verified against an independent Python GEMM reference.
- Generation 1.1: banked memory, arbitration, double buffering, integrated into `gemm_controller`'s activation and weight path.
- Generation 1.2: generic DMA channel and N-way arbitrated DMA engine.
- Generation 1.3: command processor with dependency tracking across DMA-style and GEMM resources.
- Generation 1.4: AXI4-Lite host interface and AXI4 read/write bridges.
- Generation 1.5: chip-level integration. `gemm_input_adapter` and `gemm_output_adapter` connect DMA to `gemm_controller`'s real memory instead of stand-in SRAMs, `axi4_interconnect` lets every DMA channel share one external memory port, and `animus_top` ties all of it into one module with two external ports, verified with a real external-memory-to-external-memory GEMM round trip.

Not yet started: everything past chip-level integration. That includes a higher-throughput compute architecture (larger arrays, alternative dataflows, mixed precision), support for transformer-relevant operations (attention, normalization, activation functions), sparsity and quantization, a multi-core architecture with a network-on-chip, a compiler and runtime, FPGA prototyping, and ASIC implementation. These are long-term directions, not implemented features, and none of them have RTL behind them yet.

## Getting Started

### Prerequisites

- [Icarus Verilog](http://iverilog.icarus.com/) (`iverilog`, `vvp`), supporting `-g2012`.
- Python 3 (only needed to regenerate `tb/integration/tiled_gemm_tb.v` from `tb/reference/gemm_reference.py`; the generated file is already checked in, so a plain `make regression` does not require Python).
- `make`.

### Setup

```sh
git clone https://github.com/Zeta201/animus.git
cd animus
```

### Build and run

```sh
make regression        # build and run every testbench
make animus_top_tb      # build and run just the full-chip test
make clean              # remove build/ artifacts
```

### Inspecting results

Each test writes its compiled simulation and a log to `build/<test_name>.out` and `build/<test_name>.log`. Most logs end in `ALL CHECKS PASSED`; a log containing `N CHECK(S) FAILED` means `make` reports that target as failed. `memory_bandwidth_tb` is the one exception: it has no pass/fail assertions, it just prints measured cycle counts for the record (see Performance below).

## Project Goals

The direction beyond what's implemented, roughly in order:

- A higher-throughput compute architecture: larger and alternative PE array configurations, dataflow and pipeline optimization, mixed-precision support.
- AI workloads beyond dense GEMM, particularly the operations transformer inference needs: attention, normalization, activation functions, KV caching.
- A multi-core architecture with a network-on-chip connecting independent compute clusters.
- A compiler and runtime that can target ANIMUS from a real model, rather than hand-written register sequences.
- FPGA prototyping, to get real timing, resource usage, and hardware validation instead of simulation-only verification.
- ASIC implementation, once the architecture and software stack are mature enough to justify it.
- Ongoing research into where this architecture can be competitive against established accelerators on specific workloads, and where it structurally cannot. No performance or competitiveness claims are made against any commercial accelerator today.
