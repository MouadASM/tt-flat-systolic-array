

# icarus or verilator
SIM ?= icarus
TOPLEVEL_LANG ?= verilog

VERILOG_SOURCES += $(PWD)/src/ipsp_serial.v
VERILOG_SOURCES += $(PWD)/src/project.v
VERILOG_SOURCES += $(PWD)/src/systolic_row.v


CHK_SRC   = src/project.v src/systolic_row.v src/ipsp_serial.v
CHK_TOP   = tt_um_mouadasm_flat_systolic_array
CHK_BUILD = build
CHK_IVERILOG  = iverilog -g2012 -Wall -Wno-timescale
CHK_VERILATOR = verilator --binary --timing -j 0 -Wno-fatal -Wno-lint -Wno-style

.PHONY: test lint sim-icarus sim-verilator

test: lint sim-icarus sim-verilator

lint:
	verilator --lint-only -Wall -Wno-DECLFILENAME --top-module $(CHK_TOP) $(CHK_SRC)

sim-icarus: | $(CHK_BUILD)
	$(CHK_IVERILOG) -o $(CHK_BUILD)/ipsp_icarus tb/tb_ipsp_serial.v src/ipsp_serial.v
	cd $(CHK_BUILD) && vvp -n ipsp_icarus | tee ipsp_icarus.log | tail -3 && grep -q "ALL TESTS PASSED" ipsp_icarus.log
	$(CHK_IVERILOG) -o $(CHK_BUILD)/top_icarus tb/tb_top.v $(CHK_SRC)
	cd $(CHK_BUILD) && vvp -n top_icarus | tee top_icarus.log | tail -3 && grep -q "ALL TESTS PASSED" top_icarus.log

sim-verilator: | $(CHK_BUILD)
	$(CHK_VERILATOR) --top-module tb_ipsp_serial --Mdir $(CHK_BUILD)/v_ipsp -o ipsp_verilator tb/tb_ipsp_serial.v src/ipsp_serial.v > $(CHK_BUILD)/v_ipsp.build.log
	cd $(CHK_BUILD) && ./v_ipsp/ipsp_verilator | tee ipsp_verilator.log | tail -3 && grep -q "ALL TESTS PASSED" ipsp_verilator.log
	$(CHK_VERILATOR) --top-module tb_top --Mdir $(CHK_BUILD)/v_top -o top_verilator tb/tb_top.v $(CHK_SRC) > $(CHK_BUILD)/v_top.build.log
	cd $(CHK_BUILD) && ./v_top/top_verilator | tee top_verilator.log | tail -3 && grep -q "ALL TESTS PASSED" top_verilator.log

$(CHK_BUILD):
	mkdir -p $(CHK_BUILD)

clean::
	rm -rf $(CHK_BUILD) 
