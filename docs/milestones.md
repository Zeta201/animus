# **Complete AI Accelerator Development Plan**

**Ultimate goal:** Build a custom AI accelerator from scratch, progressively develop it into a high-performance, scalable chip, and eventually compete with NVIDIA GPUs in selected AI workloads.

This is the master TODO list, from your current Verilog implementation through architecture research, FPGA, ASIC and software development.

# **Generation 0 — Compute Foundation**

Current generation

**Goal: Build a mathematically correct tiled GEMM engine.**

> **Status (updated after the 0.1–0.3 completion and hardening pass):**
> 0.1, 0.2 and 0.3 are now complete and simulation-verified, including boundary/overflow arithmetic, non-default width parameters, the 4×4 array, invalid-input rejection (new `error` output on `tile_feeder`), and multi-K-chunk accumulation with an independent reference model. 0.4 (GEMM controller) and 0.5 (output management) have not been started — they're the next work. Milestone 0 itself (GEMM correct for matrices *larger than the array*) is **not yet reached**, since that requires the controller to tile M/N/K; what's verified so far is correct GEMM for shapes that fit in one array pass, including splitting the K dimension across multiple feeder passes into the same output.

### **0.1 Processing Element (PE)**

- [x] Implement signed INT8 multiplication.
- [x] Implement INT32 accumulation.
- [x] Implement correct sign extension.
- [x] Implement accumulator clear. *(fixed to a genuine synchronous zero-clear; previously it incorrectly fused the clear with the in-flight product)*
- [x] Implement accumulator reset.
- [x] Implement valid-signal handling.
- [x] Implement activation forwarding.
- [x] Implement weight forwarding.
- [x] Verify arithmetic boundary conditions. *(`tb/pe_tb.v`: +/+, +/-, -/-, multi-cycle accumulation, clear-precedence, first-valid-after-clear, reset mid-accumulation. `tb/pe_param_tb.v`: ±128 extremes (-128×-128, -128×127, 127×127), repeated positive/negative/mixed-sign accumulation, and deliberate accumulator overflow AND underflow wraparound at a boundary-exact width — confirmed as correct, reproducible two's-complement wraparound, which is the intended arithmetic here, not saturation.)*
- [x] Parameterize arithmetic widths. *(ACT_WIDTH/WGT_WIDTH/ACC_WIDTH parameters exist and are now tested at 4/4/8 — the boundary-exact `ACC_WIDTH==ACT_WIDTH+WGT_WIDTH` case — and 16/16/40, in addition to the 8/8/32 default. An elaboration-time check now rejects `ACC_WIDTH < ACT_WIDTH+WGT_WIDTH` with a self-documenting error instead of a cryptic negative-replication failure.)*

### **0.2 PE Array**

- [x] Complete parameterized 2D systolic array.
- [x] Implement activation propagation.
- [x] Implement weight propagation.
- [x] Implement valid-wavefront propagation.
- [x] Implement independent PE accumulators.
- [x] Implement accumulator control. *(single acc_clear wire verified to reach all PEs identically, including against a non-zero prior state — see `tb/pe_array_tb.v`.)*
- [x] Verify 1×1, 2×2 and 4×4 configurations. *(1×1, 2×2 and 3×3 via `tb/tile_feeder_config_tb.v`; the full 4×4 via `tb/gemm_datapath_tb.v`, including positive-only, negative-only, mixed-sign and randomized INT8 matrices, each checked against an independent reference.)*
- [x] Verify rectangular configurations. *(1×3, 3×1, 3×2 verified via `tb/tile_feeder_config_tb.v`.)*
- [x] Verify cycle-level systolic timing. *(busy/cnt/done timing checked cycle-by-cycle against the `SKEW_MAX + k_len` formula.)*

### **0.3 Tile Feeder**

- [x] Implement activation tile storage.
- [x] Implement weight tile storage.
- [x] Implement activation write interface.
- [x] Implement weight write interface.
- [x] Implement row skewing.
- [x] Implement column skewing.
- [x] Implement tile streaming.
- [x] Implement start/busy/done handshaking. *(start-while-busy confirmed ignored; done confirmed to coincide exactly with the final accumulate, not one cycle early.)*
- [x] Implement wavefront drain handling. *(stream-length formula fixed — it previously used `max(rows,cols)-1`, undercounting the diagonal distance to the far corner PE by exactly the cases that need `rows+cols-2`.)*
- [x] Prevent writes while streaming. *(writes now gated on `!busy`; verified a conflicting write mid-stream is dropped and the original tile completes uncorrupted.)*
- [x] Handle invalid tile dimensions. *(new `error` output (one-cycle pulse): a `start` with `k_len==0` or `k_len>K_MAX` is rejected — `busy` never asserts, so the caller doesn't hang waiting on `done` — and a write with an out-of-range row/col/k index is dropped without ever indexing `act_mem`/`wgt_mem` out of bounds. Elaboration-time checks also reject `K_MAX`, `ARRAY_ROWS`, `ARRAY_COLS` < 1. Verified in `tb/tile_feeder_invalid_tb.v`, including that legitimate writes do NOT spuriously raise `error`, and that rejected out-of-range writes don't corrupt the real tile.)*
- [x] Verify all boundary conditions. *(k_len=1 minimum, k_len=K_MAX maximum, reset mid-stream with recovery, tile reload after completion, array shapes 1×1/1×3/3×1/3×3/4×4, K_MAX=1 (`tb/tile_feeder_invalid_tb.v`), and — the most important of these — multiple K-chunks (2 chunks and 3 chunks) accumulating into the same output with `acc_clear` asserted only once before the first chunk, including an explicit partial-sum check after 2 of 3 chunks to prove intermediate chunks neither clear nor corrupt prior state (`tb/gemm_datapath_tb.v`).)*

### **0.4 GEMM Controller**

- Implement GEMM controller FSM.
- Implement M tile iteration.
- Implement N tile iteration.
- Implement K tile iteration.
- Implement tile loading.
- Implement tile execution.
- Implement accumulator clearing.
- Implement partial-sum preservation across K tiles.
- Implement execution completion handling.
- Implement invalid-configuration handling.

### **0.5 Output Management**

- Implement PE accumulator readout.
- Map PE results to global matrix coordinates.
- Implement output tile collection.
- Implement final matrix assembly.
- Handle incomplete M/N tiles.
- Preserve completed output data.

### **0.6 Verification**

- [~] Create independent software GEMM reference. *(`tb/gemm_datapath_tb.v` has `compute_ref()`: a plain triple nested-loop `C[i][j]=sum(A[i][k]*B[k][j])` over shared data, written independently of the RTL's skew/cnt/mux scheduling logic, so it can't share a scheduling bug with it. It's a Verilog task within the same simulator, not a separate external-language reference model — that distinction is still open if ever needed.)*
- [x] Create PE testbench. *(`tb/pe_tb.v`, `tb/pe_param_tb.v`)*
- [x] Create PE array testbench. *(`tb/pe_array_tb.v`)*
- [x] Create tile feeder testbench. *(`tb/tile_feeder_tb.v`, `tb/tile_feeder_config_tb.v`, `tb/tile_feeder_invalid_tb.v`, `tb/gemm_datapath_tb.v`)*
- [ ] Create GEMM controller testbench. *(no controller yet — next up.)*
- [ ] Create complete tiled GEMM testbench. *(blocked on the controller.)*
- [x] Test signed INT8 edge cases. *(±128 extremes, all sign combinations, and deliberate overflow/underflow wraparound — `tb/pe_param_tb.v`.)*
- [x] Test multiple K tiles. *(2-chunk and 3-chunk K-splits into a 4×4 array, `acc_clear` asserted only before the first chunk, with an explicit partial-sum check after 2 of 3 chunks — `tb/gemm_datapath_tb.v`.)*
- [ ] Test multiple M and N tiles. *(needs the GEMM controller.)*
- [ ] Test non-multiple matrix dimensions. *(needs the GEMM controller's tiling/padding.)*
- [x] Test randomized matrices. *(one randomized signed-INT8 4×4 case via `$random`, checked against the independent reference — `tb/gemm_datapath_tb.v`. Single-seed; not yet a multi-seed/randomized regression sweep.)*
- [~] Test repeated GEMM operations. *(tile reload after completion verified in `tb/tile_feeder_tb.v`; K-chunk reloads verified in `tb/gemm_datapath_tb.v`; not yet stress-tested over many repeated loads in one run.)*
- [x] Test reset during execution. *(mid-stream reset + recovery verified at both 2×2 (`tb/tile_feeder_tb.v`) and 4×4 (`tb/gemm_datapath_tb.v`).)*
- [x] Run complete regression suite. *(seven testbenches run together — `pe_tb`, `pe_param_tb`, `pe_array_tb`, `tile_feeder_tb`, `tile_feeder_config_tb`, `tile_feeder_invalid_tb`, `gemm_datapath_tb` — zero failures as of this pass.)*
- [~] Document Phase 0 architecture. *(handshake/readout/error protocol documented in `tile_feeder.v`'s header comment and in the review's audit notes; no standalone architecture doc yet.)*



Milestone 0

&#x20;Complete tiled GEMM with correct numerical results for matrices larger than the PE array.

&#x20;**Not yet reached.** What's verified today: correct signed INT8×INT8→INT32 GEMM for matrices that fit within a single array pass (various array shapes and K depths), with a correct load → stream → done handshake. Reaching this milestone needs the GEMM controller (0.4) to tile M/N/K for matrices larger than the array, plus output management (0.5).



# **Generation 1 — Complete Functional AI Accelerator**

**Goal: Build a self-contained accelerator that can receive data, execute operations and return results.**

### **1.1 On-chip Memory System**

- Design scratchpad memory architecture.
- Implement activation SRAM.
- Implement weight SRAM.
- Implement output SRAM.
- Implement accumulator SRAM.
- Implement configurable memory banks.
- Implement memory address generation.
- Implement memory arbitration.
- Implement bank conflict handling.
- Implement data buffering.
- Implement double buffering.
- Verify memory bandwidth and access timing.

### **1.2 Data Movement**

- Design DMA architecture.
- Implement DMA read engine.
- Implement DMA write engine.
- Implement burst transfers.
- Implement configurable transfer lengths.
- Implement source/destination address generation.
- Implement strided transfers.
- Implement transfer completion signaling.
- Implement DMA error handling.
- Implement multiple DMA channels.

### **1.3 Command Processor**

- Design command format.
- Implement command queue.
- Implement command decoder.
- Implement operation configuration.
- Implement command execution.
- Implement command completion.
- Implement dependency tracking.
- Implement command error handling.

Initial commands:

```
LOAD_ACTIVATIONS
LOAD_WEIGHTS
CONFIGURE_GEMM
EXECUTE_GEMM
STORE_OUTPUT
```

### **1.4 Host Interface**

- Implement memory-mapped registers.
- Implement accelerator configuration registers.
- Implement AXI4-Lite interface.
- Implement AXI4 data interface.
- Implement start control.
- Implement status registers.
- Implement interrupt signaling.
- Implement error reporting.

### **1.5 Integration**

- Integrate compute engine and scratchpad.
- Integrate DMA and memory system.
- Integrate command processor.
- Integrate host interface.
- Implement complete execution flow.
- Verify external-memory-to-output operation.
- Build full-system testbench.



Milestone 1

&#x20;Host submits a command, accelerator loads matrices, executes GEMM, writes results to memory and signals completion.



# **Generation 2 — High-Performance Compute Architecture**

**Goal: Transform the functional accelerator into a high-throughput, energy-efficient architecture.**

### **2.1 Compute Architecture**

- Benchmark the initial 4×4 array.
- Implement 8×8 PE array.
- Implement 16×16 PE array.
- Implement 32×32 PE array.
- Investigate 64×64 PE array.
- Implement multiple independent arrays.
- Evaluate alternative PE architectures.
- Optimize MAC pipeline.
- Optimize accumulator architecture.
- Investigate specialized matrix multiplication units.

### **2.2 Dataflow Optimization**

- Benchmark output-stationary dataflow.
- Implement weight-stationary dataflow.
- Implement input-stationary dataflow.
- Investigate row-stationary dataflow.
- Compare data reuse between architectures.
- Implement configurable dataflow selection.
- Optimize tile dimensions.
- Optimize data movement between memory and compute.

### **2.3 Memory Optimization**

- Optimize scratchpad banking.
- Implement ping-pong buffering.
- Implement computation/data-transfer overlap.
- Optimize memory access patterns.
- Optimize activation reuse.
- Optimize weight reuse.
- Optimize partial-sum movement.
- Investigate distributed local memories.
- Measure memory bandwidth requirements.

### **2.4 Pipeline and Scheduling**

- Pipeline data loading.
- Pipeline computation.
- Pipeline output storage.
- Implement independent execution stages.
- Implement stall handling.
- Implement backpressure handling.
- Optimize PE utilization.
- Reduce idle cycles.
- Reduce tile transition overhead.

### **2.5 Precision Support**

- Optimize INT8 arithmetic.
- Implement INT4 arithmetic.
- Implement FP16 arithmetic.
- Implement BF16 arithmetic.
- Investigate FP8 arithmetic.
- Implement configurable accumulator precision.
- Implement mixed-precision execution.
- Implement quantization support.
- Implement dequantization support.
- Verify numerical accuracy.

### **2.6 Performance Modeling**

- Build an architectural performance simulator.
- Implement cycle estimation.
- Implement throughput estimation.
- Implement memory bandwidth modeling.
- Implement PE utilization modeling.
- Implement area estimation.
- Implement energy estimation.
- Implement roofline analysis.
- Integrate SCALE-Sim.
- Study Timeloop.
- Study Accelergy.
- Compare simulated and RTL performance.



Milestone 2

&#x20;A measured, optimized accelerator with improved throughput, utilization and performance per watt.



# **Generation 3 — Advanced AI Compute Architecture**

**Goal: Support real AI workloads, particularly modern transformer models.**

### **3.1 General Neural Network Operations**

- Implement convolution.
- Implement depthwise convolution.
- Implement pointwise convolution.
- Implement pooling.
- Implement activation functions.
- Implement residual operations.
- Implement elementwise arithmetic.

### **3.2 Transformer Compute**

- Implement linear projection acceleration.
- Implement QKV projection.
- Implement matrix multiplication for attention.
- Implement attention score computation.
- Implement softmax.
- Implement LayerNorm.
- Implement RMSNorm.
- Implement RoPE.
- Implement residual connections.
- Implement feed-forward network operations.
- Implement gated activation operations.
- Implement KV cache management.

### **3.3 Attention Architecture**

- Investigate FlashAttention-style execution.
- Implement tiled attention computation.
- Optimize attention memory access.
- Reduce intermediate tensor storage.
- Optimize long-sequence attention.
- Investigate online softmax.
- Optimize multi-head attention.
- Investigate grouped-query attention.
- Investigate multi-query attention.

### **3.4 Inference Optimization**

- Optimize transformer prefill.
- Optimize transformer decode.
- Optimize small-batch inference.
- Optimize large-batch inference.
- Optimize KV cache bandwidth.
- Optimize KV cache capacity.
- Investigate speculative decoding support.
- Investigate continuous batching.

### **3.5 Sparsity**

- Investigate structured sparsity.
- Investigate unstructured sparsity.
- Implement zero detection.
- Implement zero-skipping.
- Implement sparse matrix multiplication.
- Implement compressed sparse representations.
- Investigate block-sparse computation.
- Benchmark sparse execution.

### **3.6 Quantization**

- Implement INT8 inference.
- Implement INT4 inference.
- Investigate FP8 inference.
- Implement per-tensor scaling.
- Implement per-channel scaling.
- Implement mixed-precision operations.
- Investigate lower-bit formats.
- Measure accuracy versus throughput.



Milestone 3

&#x20;Execute representative transformer inference workloads using your own hardware architecture.



# **Generation 4 — Multi-Core Accelerator Architecture**

**Goal: Scale from one systolic array to a large parallel AI accelerator.**

### **4.1 Compute Clusters**

- Design compute cluster architecture.
- Integrate multiple systolic arrays per cluster.
- Implement local scratchpad memory.
- Implement local accumulator memory.
- Implement local controllers.
- Implement local post-processing units.
- Implement cluster-level scheduling.
- Benchmark multiple clusters.

### **4.2 Network-on-Chip**

- Study NoC architectures.
- Implement mesh topology.
- Investigate ring topology.
- Investigate crossbar architecture.
- Implement routers.
- Implement routing algorithms.
- Implement arbitration.
- Implement congestion management.
- Implement flow control.
- Implement inter-cluster communication.
- Benchmark NoC bandwidth and latency.

### **4.3 Advanced Memory System**

- Design hierarchical memory architecture.
- Implement distributed SRAM.
- Implement shared SRAM.
- Investigate last-level cache.
- Implement memory controllers.
- Investigate external DDR memory.
- Investigate HBM integration.
- Optimize memory bandwidth.
- Optimize memory capacity.
- Investigate memory compression.

### **4.4 Parallel Scheduling**

- Implement multiple command queues.
- Implement operation dependencies.
- Implement parallel execution.
- Implement workload scheduling.
- Implement cluster load balancing.
- Implement resource allocation.
- Implement priority scheduling.
- Implement dynamic scheduling.
- Investigate preemption and context switching.

### **4.5 Scalability**

- Benchmark one cluster.
- Benchmark two clusters.
- Benchmark four clusters.
- Investigate larger cluster configurations.
- Measure interconnect bottlenecks.
- Measure memory bottlenecks.
- Optimize scaling efficiency.
- Evaluate performance per area.



Milestone 4

&#x20;A scalable multi-cluster AI accelerator with distributed compute, memory and interconnect.



# **Generation 5 — Compiler, Runtime and Software Ecosystem**

**Goal: Run real AI models without manually programming individual hardware operations.**

### **5.1 Hardware Software Interface**

- Define hardware instruction set or command interface.
- Define tensor operation descriptors.
- Define memory management interface.
- Implement hardware abstraction layer.
- Implement device driver.
- Implement runtime library.
- Implement command submission.
- Implement synchronization.
- Implement error reporting.

### **5.2 Compiler**

- Study compiler architecture.
- Study MLIR.
- Design accelerator-specific intermediate representation.
- Implement tensor operation lowering.
- Implement GEMM mapping.
- Implement convolution mapping.
- Implement attention mapping.
- Implement memory planning.
- Implement operation fusion.
- Implement tiling optimization.
- Implement dataflow selection.
- Implement precision selection.
- Implement scheduling optimization.

### **5.3 Framework Integration**

- Study ONNX.
- Implement ONNX model import.
- Investigate PyTorch integration.
- Integrate with IREE where appropriate.
- Implement model execution runtime.
- Implement supported operator library.
- Implement model profiling.
- Implement performance reporting.

### **5.4 Model Execution**

- Run a simple neural network.
- Run a convolutional network.
- Run a small transformer.
- Run a language model.
- Benchmark transformer prefill.
- Benchmark transformer decode.
- Validate model accuracy.
- Optimize model execution.



Milestone 5

&#x20;Execute actual AI models through a compiler and runtime designed for your accelerator.



# **Generation 6 — FPGA Prototyping**

**Goal: Validate the architecture on actual programmable hardware.**

### **6.1 FPGA Preparation**

- Select an FPGA development board.
- Understand FPGA architecture.
- Learn block RAM and UltraRAM.
- Understand DSP slices.
- Understand FPGA clocking.
- Adapt RTL for FPGA synthesis.
- Create FPGA build scripts.

### **6.2 Hardware Integration**

- Integrate compute arrays.
- Integrate scratchpad memory.
- Integrate DMA.
- Integrate memory controller.
- Integrate host interface.
- Implement FPGA control interface.
- Implement data transfer infrastructure.

### **6.3 FPGA Validation**

- Run hardware GEMM.
- Verify numerical correctness.
- Measure clock frequency.
- Measure resource utilization.
- Measure BRAM/URAM usage.
- Measure DSP usage.
- Measure throughput.
- Measure memory bandwidth.
- Estimate power consumption.
- Compare FPGA results against simulation.

### **6.4 FPGA Optimization**

- Optimize timing closure.
- Optimize resource utilization.
- Optimize memory architecture.
- Optimize compute pipeline.
- Optimize clock frequency.
- Benchmark real workloads.



Milestone 6

&#x20;A working FPGA-based prototype of your AI accelerator.



# **Generation 7 — ASIC Design and Physical Implementation**

**Goal: Convert the accelerator architecture into a physical chip design.**

### **7.1 RTL and Synthesis**

- Finalize synthesizable RTL.
- Establish synthesis constraints.
- Define clock constraints.
- Define reset strategy.
- Run RTL synthesis.
- Analyze synthesized netlist.
- Analyze cell utilization.
- Analyze timing.
- Optimize critical paths.

### **7.2 Physical Design**

- Select target process technology.
- Understand standard-cell libraries.
- Perform floorplanning.
- Plan SRAM placement.
- Perform power planning.
- Perform placement.
- Perform clock tree synthesis.
- Perform routing.
- Run static timing analysis.
- Analyze congestion.
- Analyze signal integrity.

### **7.3 Power and Reliability**

- Perform power analysis.
- Analyze dynamic power.
- Analyze leakage power.
- Analyze IR drop.
- Analyze electromigration.
- Optimize clock distribution.
- Optimize power distribution.
- Investigate thermal constraints.

### **7.4 Test and Validation**

- Implement design-for-test architecture.
- Investigate scan chains.
- Investigate memory BIST.
- Develop test patterns.
- Perform gate-level simulation.
- Perform post-layout timing verification.
- Perform post-layout power estimation.

### **7.5 Fabrication**

- Select an appropriate fabrication process.
- Prepare final design database.
- Complete tapeout requirements.
- Fabricate a prototype chip.
- Develop a chip test board.
- Bring up the silicon.
- Validate hardware functionality.
- Measure actual power and performance.
- Compare silicon results with predictions.

Tools to investigate:

- [Yosys](https://yosyshq.net/yosys/?utm_source=chatgpt.com)
- [OpenROAD](https://openroad.readthedocs.io/?utm_source=chatgpt.com)
- [OpenLane](https://openlane2.readthedocs.io/?utm_source=chatgpt.com)
- [Verilator](https://verilator.org/?utm_source=chatgpt.com)
- [SkyWater 130 nm](https://www.skywatertechnology.com/sky130/?utm_source=chatgpt.com)



Milestone 7

&#x20;A fabricated and validated AI accelerator prototype.



# **Generation 8 — Competitive Architecture Research**

**Goal: Develop architectural innovations that can outperform established accelerators in selected workloads.**

This is where the project moves beyond implementing existing architectures.

### **8.1 Research and Benchmarking**

- Establish baseline accelerator performance.
- Benchmark against reference systolic architectures.
- Benchmark against Gemmini.
- Study Google TPU architectures.
- Study NVIDIA Tensor Core architectures.
- Study Cerebras architectures.
- Study Tenstorrent architectures.
- Analyze performance bottlenecks.
- Analyze energy bottlenecks.
- Analyze memory bottlenecks.
- Identify specific workload opportunities.

### **8.2 Novel Architecture Research**

- Investigate new dataflow architectures.
- Investigate compute-memory co-design.
- Investigate near-memory computing.
- Investigate processing-in-memory opportunities.
- Investigate adaptive precision architectures.
- Investigate dynamic precision allocation.
- Investigate novel sparse computation architectures.
- Investigate transformer-specific compute architectures.
- Investigate advanced NoC designs.
- Investigate workload-aware scheduling.
- Investigate power-aware execution.
- Investigate novel memory hierarchy designs.

### **8.3 Performance Optimization**

- Improve sustained TOPS.
- Improve TOPS/W.
- Improve memory bandwidth utilization.
- Improve PE utilization.
- Improve area efficiency.
- Reduce inference latency.
- Improve tokens per second.
- Improve scaling efficiency.
- Reduce data movement.
- Optimize performance for target workloads.

### **8.4 Competitive Evaluation**

- Select target AI workloads.
- Select comparable commercial accelerators.
- Establish fair benchmarking conditions.
- Compare performance at equivalent precision.
- Compare power consumption.
- Compare performance per watt.
- Compare latency.
- Compare model accuracy.
- Publish reproducible benchmark results.
- Identify areas where your architecture has a measurable advantage.
- Iterate on the architecture based on experimental results.



Milestone 8

&#x20;An accelerator with demonstrated architectural advantages over existing solutions in selected AI workloads.



# **9. Continuous Engineering Requirements**

These are not one-time phases. Maintain them throughout the project.

### **Verification**

- Maintain automated regression tests.
- Maintain randomized testing.
- Maintain reference models.
- Perform formal verification where practical.
- Verify every major architectural change.
- Track bugs and design limitations.

### **Performance**

- Maintain performance benchmarks.
- Track peak and sustained TOPS.
- Track TOPS/W.
- Track memory bandwidth.
- Track utilization.
- Track latency.
- Track area.
- Track tokens/second.
- Maintain comparable benchmark configurations.

### **Documentation**

- Maintain architecture specifications.
- Maintain RTL module documentation.
- Document interfaces and protocols.
- Document memory organization.
- Document dataflow decisions.
- Document supported precision formats.
- Document performance results.
- Document architectural experiments.
- Maintain versioned architecture generations.

### **Research**

- Read relevant architecture papers.
- Study commercial accelerator designs.
- Reproduce relevant research results where practical.
- Identify architectural limitations.
- Formulate measurable research hypotheses.
- Design controlled experiments.
- Publish meaningful results.

# **10. Recommended Execution Order**

This is the high-level progression I would follow.

| Order | Generation   | Primary deliverable                   |
| ----- | ------------ | ------------------------------------- |
| 1     | Generation 0 | Correct tiled GEMM engine             |
| 2     | Generation 1 | Complete functional accelerator       |
| 3     | Generation 2 | Optimized compute architecture        |
| 4     | Generation 3 | Transformer-capable accelerator       |
| 5     | Generation 4 | Multi-cluster architecture            |
| 6     | Generation 5 | Compiler and software ecosystem       |
| 7     | Generation 6 | FPGA prototype                        |
| 8     | Generation 7 | ASIC implementation                   |
| 9     | Generation 8 | Competitive architectural innovations |

These generations are not strictly sequential. Performance modeling, benchmarking, architecture research and verification should begin in Generation 0 and continue throughout.

**The guiding principle:** Do not measure progress by how many components you have implemented. Measure it by how much real AI workload performance you can demonstrate, at what power consumption, and with what silicon area.

Your first target is a correct tiled GEMM engine. Your long-term target is a complete, programmable, scalable AI accelerator with a measurable competitive advantage.