# sys_top.sdc derives the PLL clocks and already separates MiSTer's other
# domains. Treat the independent TV raster as its own clock group so the
# mailbox, dual-clock RAM and MiSTer video CDCs do not use PLL edge timing.
set tv525_clock [get_clocks {*|tv525_pll|*|divclk}]
if {[get_collection_size $tv525_clock] != 1} {
    post_message -type error "Expected one TV525 PLL output clock"
} else {
    set_clock_groups -asynchronous -group $tv525_clock
}
