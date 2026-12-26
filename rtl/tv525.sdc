# TV raster clock, read after sys/sys_top.sdc.
set tv_clock     [get_clocks {*|tv525_pll|*|divclk}]
set memory_clock [get_clocks {emu|pll|pll_inst|altera_pll_i|*[0].*|divclk}]
set source_clock [get_clocks {emu|pll|pll_inst|altera_pll_i|*[1].*|divclk}]

# Cut the TV clock from everything but the memory clock, whose crossings
# tv525_constrain limits.
set other_clocks [remove_from_collection [get_clocks *] \
    [add_to_collection $tv_clock $memory_clock]]
set_false_path -from $tv_clock -to $other_clocks
set_false_path -from $other_clocks -to $tv_clock
set_false_path -to [get_pins -compatibility_mode {*emu|tv_reset_pipe*|clrn}]
set_false_path -to [get_registers {*tv_mem_reset_meta}]

source rtl/TV525/tv525_constraints.tcl
tv525_constrain crt_tv $source_clock $memory_clock $tv_clock
