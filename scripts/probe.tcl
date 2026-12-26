open_hw_manager
connect_hw_server
set targets [get_hw_targets -quiet]
puts "JTAG targets: [llength $targets]"
foreach t $targets {puts $t}
disconnect_hw_server
close_hw_manager
