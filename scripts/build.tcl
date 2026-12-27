read_verilog -sv [glob ../rtl/*.sv]
read_xdc ../scripts/board.xdc
synth_design -top board -part xc7a35tfgg484-2
report_utilization -file synth.rpt
opt_design
place_design -directive Explore
phys_opt_design
route_design
# Temporarily tighten setup for post-route optimization only.
set cpu_clk [get_clocks -of_objects [get_pins pll/CLKOUT0]]
set_clock_uncertainty -setup 0.350 $cpu_clk
phys_opt_design -directive AggressiveExplore
set_clock_uncertainty -setup 0.000 $cpu_clk
report_utilization -file area.rpt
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
