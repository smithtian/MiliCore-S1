set root [file normalize [file join [file dirname [info script]] ..]]
set dir [file join $root vivado]
set project [file join $dir MiliCore.xpr]
if {![file exists $project]} {
    create_project MiliCore $dir -part xc7a35tfgg484-2
    add_files -norecurse [glob $root/rtl/*.sv]
    add_files -norecurse $root/build/demo.hex
    set_property file_type {Memory Initialization Files} [get_files demo.hex]
    add_files -fileset constrs_1 -norecurse $root/scripts/board.xdc
    set_property top board [get_filesets sources_1]
    update_compile_order -fileset sources_1
    close_project
}
open_project $project
set mig [file join $root build ddr_ip ddr_ip.srcs sources_1 ip ddr_mig ddr_mig.xci]
if {![file exists $mig]} {error "Generate MIG first using scripts/mig.tcl from build/"}
foreach src [list $root/rtl/ddr_bridge.sv $root/rtl/debug_scan.sv $root/rtl/milicore_video.sv $root/rtl/ethernet.sv $mig] {
    if {![llength [get_files -quiet [file tail $src]]]} {add_files -norecurse $src}
}
if {[file exists $root/build/compact.hex]} {
    if {![llength [get_files -quiet compact.hex]]} {
        add_files -norecurse $root/build/compact.hex
    }
    set_property file_type {Memory Initialization Files} [get_files compact.hex]
}
set compact [expr {[lsearch -exact $argv -legacy] < 0}]
if {$compact && ![file exists $root/build/compact.hex]} {error "Build compact.hex first"}
set_property generic COMPACT=$compact [get_filesets sources_1]
update_compile_order -fileset sources_1
set run [get_runs impl_1]
set cdc [file join $root scripts ddr_cdc.tcl]
if {[get_property STEPS.ROUTE_DESIGN.TCL.POST $run] eq $cdc} {
    reset_property STEPS.ROUTE_DESIGN.TCL.POST $run
}
set_property STEPS.PLACE_DESIGN.TCL.PRE $cdc $run
set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE ExtraNetDelay_high $run
set_property STEPS.PHYS_OPT_DESIGN.IS_ENABLED true $run
set_property STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE AggressiveExplore $run
set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE Explore $run
puts "CHECK [get_property PART [current_project]] [get_property TOP [get_filesets sources_1]]"
foreach f [get_files] {puts "SOURCE $f [get_property FILE_TYPE $f]"}
close_project
