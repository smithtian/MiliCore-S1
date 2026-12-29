source [file join [file dirname [info script]] ../scripts/debug.tcl]
proc mc::open_hw_manager {} {}
proc mc::get_hw_servers args {return localhost}
proc mc::get_hw_targets args {return fake}
proc mc::current_hw_target t {}
proc mc::get_property {prop t} {
    if {$prop eq "IS_OPENED"} {return $::opened}
    return $::freq
}
proc mc::set_property {prop value t} {set ::freq $value}
proc mc::open_hw_target args {set ::opened 1}
proc mc::close_hw_target t {set ::opened 0}
proc mc::run_state_hw_jtag state {}
proc mc::scan_ir_hw_jtag {len flag data} {
    if {$len!=6 || $data ne "02"} {error "bad USER1 opcode"}
}
set opened 0
set freq 15000000
set id 000000001362d093
set sent {}
proc mc::scan_dr_hw_jtag {len flag data} {
    if {$len==64} {return $::id}
    if {$len!=56 || $flag ne "-tdi"} {error "bad command"}
    if {$data ne "0"} {lappend ::sent $data}
    return 15055fdeadbeef
}
mc::connect
mc::cmd status
mc::cmd halt 15
mc::cmd break 1 0x40000638
mc::cmd write 8 31 0xffffffff
mc::cmd step 1
if {[mc::cmd pc 1] ne "0xdeadbeef"} {error "bad PC"}
mc::cmd read 2 0
mc::cmd clear 1
mc::cmd jump 4 0x1000
mc::cmd resume 15
foreach bad {{read 3 1} {write 1 0 3} {break 1 2} {read 1 32} {step 0} {halt 16} {resume}} {
    if {![catch {mc::cmd {*}$bad}]} {error "accepted $bad"}
}
if {$sent ne {d51f0000000000 d5410040000638 d5781fffffffff d5310000000000 d5810000000000 d5620000000000 d5510000000000 d5940000001000 d52f0000000000}} {error $sent}
mc::disconnect
set id 123456780362d093
if {![catch {mc::connect}] || $opened || $freq!=15000000} {error "unexpected chain accepted or cable not restored"}
if {[file exists build/ddr_app.elf]} {
    set address [mc::symbol build/ddr_app.elf vTaskSwitchContext]
    if {[mc::symbol build/ddr_app.elf $address] ne "vTaskSwitchContext+0x0"} {error "ELF lookup failed"}
}
puts "PASS USER1 host encoding"
