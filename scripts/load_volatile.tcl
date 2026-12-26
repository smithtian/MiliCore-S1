set bitfile [file normalize [file join [file dirname [info script]] ../build/board.bit]]
if {![file exists $bitfile]} {error "Missing bitstream"}
if {[llength [get_hw_servers -quiet]] == 0} {
    connect_hw_server -url localhost:3121
}
set link [get_hw_targets -quiet */Digilent/*]
if {[llength $link]!=1} {error "Expected a single matching Digilent cable"}
current_hw_target $link
if {![get_property IS_OPENED $link]} {open_hw_target $link}
set chip [get_hw_devices -quiet xc7a35t_0]
if {[llength $chip]!=1 || [llength [get_hw_devices]]!=1} {error "Unexpected chain"}
current_hw_device $chip
set_property PROBES.FILE {} $chip
set_property FULL_PROBES.FILE {} $chip
set_property PROGRAM.FILE $bitfile $chip
program_hw_devices $chip
refresh_hw_device -update_hw_probes false $chip
set done [get_property REGISTER.IR.BIT5_DONE $chip]
puts "MiliCore DONE=$done"
if {$done ne "1"} {error "FPGA configuration failed"}
