SIM       := iverilog
SIM_FLAGS := -g2012
VVP       := vvp
BUILD_DIR := build

RTL_PE         := rtl/pe.v
RTL_ARRAY      := rtl/pe.v rtl/pe_array.v
RTL_FEEDER     := rtl/pe.v rtl/pe_array.v rtl/buffers/tile_feeder.v
RTL_ACT_SRAM     := rtl/memory/activation_sram.v
RTL_WGT_SRAM     := rtl/memory/weight_sram.v
RTL_OUT_SRAM     := rtl/memory/output_sram.v
RTL_ACC_SRAM     := rtl/memory/accumulator_sram.v
RTL_ARBITER      := rtl/memory/memory_arbiter.v
RTL_BANKED       := rtl/memory/memory_arbiter.v rtl/memory/banked_memory.v
RTL_DBUF         := rtl/memory/double_buffer.v
RTL_FIFO         := rtl/memory/request_fifo.v
RTL_BANDWIDTH    := rtl/memory/memory_arbiter.v rtl/memory/banked_memory.v rtl/memory/double_buffer.v
RTL_CONTROLLER   := rtl/pe.v rtl/pe_array.v rtl/buffers/tile_feeder.v rtl/memory/output_sram.v $(RTL_BANKED) $(RTL_DBUF) $(RTL_FIFO) rtl/controller/gemm_controller.v
RTL_DMA_ARBITER  := rtl/dma/dma_arbiter.v
RTL_DMA_CHANNEL  := rtl/dma/dma_channel.v
RTL_DMA_ENGINE   := rtl/dma/dma_arbiter.v rtl/dma/dma_channel.v rtl/dma/dma_engine.v rtl/memory/activation_sram.v rtl/memory/weight_sram.v
RTL_CMD_PROC     := rtl/command/command_processor.v
RTL_CMD_SYSTEM   := rtl/dma/dma_channel.v rtl/command/command_processor.v $(RTL_CONTROLLER) rtl/memory/activation_sram.v rtl/memory/weight_sram.v
RTL_AXI4LITE_REGS := rtl/host/axi4lite_slave_regs.v rtl/command/command_processor.v
RTL_AXI4_RBRIDGE  := rtl/host/axi4_read_bridge.v tb/reference/axi4_slave_mem.v
RTL_AXI4_WBRIDGE  := rtl/host/axi4_write_bridge.v rtl/memory/request_fifo.v tb/reference/axi4_slave_mem.v
RTL_HOST_SYSTEM   := rtl/host/axi4lite_slave_regs.v rtl/host/axi4_read_bridge.v rtl/host/axi4_write_bridge.v rtl/command/command_processor.v rtl/dma/dma_channel.v rtl/memory/activation_sram.v rtl/memory/weight_sram.v $(RTL_CONTROLLER) tb/reference/axi4_slave_mem.v
RTL_GEMM_IN_ADAPTER  := rtl/controller/gemm_input_adapter.v rtl/memory/request_fifo.v
RTL_GEMM_OUT_ADAPTER := rtl/controller/gemm_output_adapter.v
RTL_AXI4_INTERCONNECT := rtl/host/axi4_interconnect.v rtl/dma/dma_arbiter.v rtl/host/axi4_read_bridge.v rtl/host/axi4_write_bridge.v rtl/memory/request_fifo.v tb/reference/axi4_slave_mem.v
RTL_ANIMUS_TOP := rtl/host/axi4lite_slave_regs.v rtl/host/axi4_read_bridge.v rtl/host/axi4_write_bridge.v rtl/host/axi4_interconnect.v rtl/command/command_processor.v rtl/dma/dma_arbiter.v rtl/dma/dma_channel.v rtl/controller/gemm_input_adapter.v rtl/controller/gemm_output_adapter.v $(RTL_CONTROLLER) rtl/top/animus_top.v tb/reference/axi4_slave_mem.v

TESTS := pe_tb pe_param_tb pe_array_tb tile_feeder_tb tile_feeder_config_tb tile_feeder_invalid_tb gemm_datapath_tb gemm_controller_tb tiled_gemm_tb activation_sram_tb weight_sram_tb output_sram_tb accumulator_sram_tb memory_arbiter_tb banked_memory_tb double_buffer_tb request_fifo_tb gemm_overlap_tb pe_array_benchmark_tb gemm_arbitration_tb memory_bandwidth_tb dma_arbiter_tb dma_channel_tb dma_engine_tb command_processor_tb command_processor_system_tb axi4lite_slave_regs_tb axi4_read_bridge_tb axi4_write_bridge_tb host_interface_system_tb gemm_input_adapter_tb gemm_output_adapter_tb axi4_interconnect_tb animus_top_tb

SRC_pe_tb                  := $(RTL_PE) tb/unit/pe_tb.v
SRC_pe_param_tb             := $(RTL_PE) tb/unit/pe_param_tb.v
SRC_pe_array_tb             := $(RTL_ARRAY) tb/unit/pe_array_tb.v
SRC_tile_feeder_tb          := $(RTL_FEEDER) tb/unit/tile_feeder_tb.v
SRC_tile_feeder_config_tb   := $(RTL_FEEDER) tb/integration/tile_feeder_config_tb.v
SRC_tile_feeder_invalid_tb  := $(RTL_FEEDER) tb/unit/tile_feeder_invalid_tb.v
SRC_gemm_datapath_tb        := $(RTL_FEEDER) tb/integration/gemm_datapath_tb.v
SRC_gemm_controller_tb      := $(RTL_CONTROLLER) tb/unit/gemm_controller_tb.v
SRC_tiled_gemm_tb           := $(RTL_CONTROLLER) tb/integration/tiled_gemm_tb.v
SRC_activation_sram_tb      := $(RTL_ACT_SRAM) tb/unit/activation_sram_tb.v
SRC_weight_sram_tb          := $(RTL_WGT_SRAM) tb/unit/weight_sram_tb.v
SRC_output_sram_tb          := $(RTL_OUT_SRAM) tb/unit/output_sram_tb.v
SRC_accumulator_sram_tb     := $(RTL_ACC_SRAM) tb/unit/accumulator_sram_tb.v
SRC_memory_arbiter_tb       := $(RTL_ARBITER) tb/unit/memory_arbiter_tb.v
SRC_banked_memory_tb        := $(RTL_BANKED) tb/unit/banked_memory_tb.v
SRC_double_buffer_tb        := $(RTL_DBUF) tb/unit/double_buffer_tb.v
SRC_request_fifo_tb         := $(RTL_FIFO) tb/unit/request_fifo_tb.v
SRC_gemm_overlap_tb         := $(RTL_CONTROLLER) tb/integration/gemm_overlap_tb.v
SRC_pe_array_benchmark_tb   := $(RTL_CONTROLLER) tb/integration/pe_array_benchmark_tb.v
SRC_gemm_arbitration_tb     := $(RTL_CONTROLLER) tb/integration/gemm_arbitration_tb.v
SRC_memory_bandwidth_tb     := $(RTL_BANDWIDTH) tb/integration/memory_bandwidth_tb.v
SRC_dma_arbiter_tb          := $(RTL_DMA_ARBITER) tb/unit/dma_arbiter_tb.v
SRC_dma_channel_tb          := $(RTL_DMA_CHANNEL) tb/unit/dma_channel_tb.v
SRC_dma_engine_tb           := $(RTL_DMA_ENGINE) tb/integration/dma_engine_tb.v
SRC_command_processor_tb        := $(RTL_CMD_PROC) tb/unit/command_processor_tb.v
SRC_command_processor_system_tb := $(RTL_CMD_SYSTEM) tb/integration/command_processor_system_tb.v
SRC_axi4lite_slave_regs_tb      := $(RTL_AXI4LITE_REGS) tb/unit/axi4lite_slave_regs_tb.v
SRC_axi4_read_bridge_tb         := $(RTL_AXI4_RBRIDGE) tb/unit/axi4_read_bridge_tb.v
SRC_axi4_write_bridge_tb        := $(RTL_AXI4_WBRIDGE) tb/unit/axi4_write_bridge_tb.v
SRC_host_interface_system_tb    := $(RTL_HOST_SYSTEM) tb/integration/host_interface_system_tb.v
SRC_gemm_input_adapter_tb       := $(RTL_GEMM_IN_ADAPTER) tb/unit/gemm_input_adapter_tb.v
SRC_gemm_output_adapter_tb      := $(RTL_GEMM_OUT_ADAPTER) tb/unit/gemm_output_adapter_tb.v
SRC_axi4_interconnect_tb        := $(RTL_AXI4_INTERCONNECT) tb/unit/axi4_interconnect_tb.v
SRC_animus_top_tb               := $(RTL_ANIMUS_TOP) tb/integration/animus_top_tb.v

.DEFAULT_GOAL := regression
.PHONY: all regression clean $(TESTS)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

tb/integration/tiled_gemm_tb.v: tb/reference/gemm_reference.py
	python3 tb/reference/gemm_reference.py

define TEST_RULE
$(BUILD_DIR)/$(1).out: $$(SRC_$(1)) | $(BUILD_DIR)
	$(SIM) $(SIM_FLAGS) -o $$@ $$(SRC_$(1))

$(1): $(BUILD_DIR)/$(1).out
	@$(VVP) $(BUILD_DIR)/$(1).out | tee $(BUILD_DIR)/$(1).log
	@! grep -q "CHECK(S) FAILED" $(BUILD_DIR)/$(1).log
endef

$(foreach t,$(TESTS),$(eval $(call TEST_RULE,$(t))))

regression: $(TESTS)

clean:
	rm -rf $(BUILD_DIR)
