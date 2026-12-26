read_verilog -sv [glob ../rtl/*.sv]
read_xdc ../scripts/board.xdc
synth_design -top board -part xc7a35tfgg484-2
report_utilization -file synth.rpt
opt_design
place_design
route_design
report_utilization -file area.rpt
report_timing_summary -file timing.rpt
report_route_status -file route.rpt
write_checkpoint -force board.dcp
write_bitstream -force board.bit
