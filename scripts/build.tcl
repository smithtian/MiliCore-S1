set_part xc7a35tfgg484-2
read_ip ddr_ip/ddr_ip.srcs/sources_1/ip/ddr_mig/ddr_mig.xci
read_verilog -sv [glob ../rtl/*.sv]
read_xdc ../scripts/board.xdc
set compact [expr {[lsearch -exact $argv -legacy] < 0}]
synth_design -top board -generic COMPACT=$compact -part xc7a35tfgg484-2
report_utilization -file synth.rpt
opt_design
write_checkpoint -force optimized.dcp
source ../scripts/ddr_cdc.tcl
place_design -directive ExtraNetDelay_high
phys_opt_design -directive AggressiveExplore
route_design -directive Explore
write_checkpoint -force routed.dcp
# Temporarily tighten setup for post-route optimization only.
set cpu_clk [get_clocks -of_objects [get_pins pll/CLKOUT0]]
set_clock_uncertainty -setup 0.350 $cpu_clk
phys_opt_design -directive AggressiveExplore
set_clock_uncertainty -setup 0.000 $cpu_clk
report_utilization -file area.rpt
report_utilization -hierarchical -hierarchical_depth 5 -file hierarchy.rpt
report_timing_summary -file timing.rpt
report_route_status -file route.rpt
write_checkpoint -force board.dcp
set sys [get_clocks -of_objects [get_pins pll/CLKOUT0]]
if {[llength $sys]!=1 || abs([get_property PERIOD $sys] - 13.333) > 0.002} {
    error "Expected a 75 MHz CPU clock"
}
foreach delay {max min} {
    set worst [get_timing_paths -delay_type $delay -max_paths 1]
    if {[llength $worst]!=1 || [get_property SLACK $worst] < 0} {
        error "Failed $delay timing. Do not program."
    }
}
write_bitstream -force board.bit
