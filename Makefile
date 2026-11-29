SIM       := iverilog
SIM_FLAGS := -g2012
VVP       := vvp
BUILD_DIR := build

RTL_PE     := rtl/pe.v
RTL_ARRAY  := rtl/pe.v rtl/pe_array.v
RTL_FEEDER := rtl/pe.v rtl/pe_array.v rtl/buffers/tile_feeder.v

TESTS := pe_tb pe_param_tb pe_array_tb tile_feeder_tb tile_feeder_config_tb tile_feeder_invalid_tb gemm_datapath_tb

SRC_pe_tb                  := $(RTL_PE) tb/pe_tb.v
SRC_pe_param_tb             := $(RTL_PE) tb/pe_param_tb.v
SRC_pe_array_tb             := $(RTL_ARRAY) tb/pe_array_tb.v
SRC_tile_feeder_tb          := $(RTL_FEEDER) tb/tile_feeder_tb.v
SRC_tile_feeder_config_tb   := $(RTL_FEEDER) tb/tile_feeder_config_tb.v
SRC_tile_feeder_invalid_tb  := $(RTL_FEEDER) tb/tile_feeder_invalid_tb.v
SRC_gemm_datapath_tb        := $(RTL_FEEDER) tb/gemm_datapath_tb.v

.DEFAULT_GOAL := regression
.PHONY: all regression clean $(TESTS)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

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
