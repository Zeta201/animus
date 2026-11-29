SIM       := iverilog
SIM_FLAGS := -g2012
VVP       := vvp
BUILD_DIR := build

RTL_PE         := rtl/pe.v
RTL_ARRAY      := rtl/pe.v rtl/pe_array.v
RTL_FEEDER     := rtl/pe.v rtl/pe_array.v rtl/buffers/tile_feeder.v
RTL_CONTROLLER := rtl/pe.v rtl/pe_array.v rtl/buffers/tile_feeder.v rtl/controller/gemm_controller.v
RTL_MEMORY     := rtl/memory/activation_sram.v

TESTS := pe_tb pe_param_tb pe_array_tb tile_feeder_tb tile_feeder_config_tb tile_feeder_invalid_tb gemm_datapath_tb gemm_controller_tb tiled_gemm_tb activation_sram_tb

SRC_pe_tb                  := $(RTL_PE) tb/pe_tb.v
SRC_pe_param_tb             := $(RTL_PE) tb/pe_param_tb.v
SRC_pe_array_tb             := $(RTL_ARRAY) tb/pe_array_tb.v
SRC_tile_feeder_tb          := $(RTL_FEEDER) tb/tile_feeder_tb.v
SRC_tile_feeder_config_tb   := $(RTL_FEEDER) tb/tile_feeder_config_tb.v
SRC_tile_feeder_invalid_tb  := $(RTL_FEEDER) tb/tile_feeder_invalid_tb.v
SRC_gemm_datapath_tb        := $(RTL_FEEDER) tb/gemm_datapath_tb.v
SRC_gemm_controller_tb      := $(RTL_CONTROLLER) tb/unit/gemm_controller_tb.v
SRC_tiled_gemm_tb           := $(RTL_CONTROLLER) tb/integration/tiled_gemm_tb.v
SRC_activation_sram_tb      := $(RTL_MEMORY) tb/activation_sram_tb.v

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
