# Generate the board-specific MIG once in a disposable build project.
set cfg [file normalize ../scripts/ddr.prj]
create_project -force ddr_ip ./ddr_ip -part xc7a35tfgg484-2
create_ip -name mig_7series -vendor xilinx.com -library ip -version 4.2 -module_name ddr_mig
set ip [get_ips ddr_mig]
set_property CONFIG.XML_INPUT_FILE $cfg $ip
generate_target all $ip
close_project
set_part xc7a35tfgg484-2
read_ip ddr_ip/ddr_ip.srcs/sources_1/ip/ddr_mig/ddr_mig.xci
synth_ip [get_ips ddr_mig]
puts "MIG READY"
