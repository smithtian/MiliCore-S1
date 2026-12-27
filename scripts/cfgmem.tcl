# Vivado batch, run from build/. The explicit install action overwrites
# the existing FPGA startup image. Never erase the complete device.
if {[llength $argv]!=3} {error "Expected action, Digilent serial and backup path"}
lassign $argv action serial backup
if {![regexp {^[0-9]+$} $serial]} {error "Expected a numeric Digilent serial"}
if {$action ni {backup install reboot}} {error "Use backup, install or reboot"}
if {$action eq "backup" && [file exists $backup]} {error "Backup already exists"}
if {$action eq "install"} {
    if {![file exists $backup] || [file size $backup]!=16777216} {error "Missing 16 MiB backup"}
    if {![file exists board.bit] || [file size board.bit]>=2097152} {error "Missing/oversized board.bit"}
    write_cfgmem -force -format mcs -interface SPIx1 -size 16 -loadbit "up 0x0 board.bit" -file startup.mcs
}
open_hw_manager
connect_hw_server -url localhost:3121
set link [get_hw_targets -quiet */Digilent/$serial]
if {[llength $link]!=1} {error "Board missing"}
current_hw_target $link
open_hw_target
set chip [get_hw_devices -quiet xc7a35t_0]
if {[llength $chip]!=1 || [llength [get_hw_devices]]!=1} {error "Unexpected JTAG chain"}
current_hw_device $chip
refresh_hw_device -update_hw_probes false $chip
if {$action ne "reboot"} {
    set mem [create_hw_cfgmem -hw_device $chip [lindex [get_cfgmem_parts mt25ql128-spi-x1_x2_x4] 0]]
    create_hw_bitstream -hw_device $chip [get_property PROGRAM.HW_CFGMEM_BITFILE $chip]
    program_hw_devices $chip
    refresh_hw_device -update_hw_probes false $chip
    if {$action eq "backup"} {
        readback_hw_cfgmem -all -format bin -file [file normalize $backup] $mem
        if {[file size $backup]!=16777216} {error "Incomplete backup"}
        puts "BACKUP OK"
    } else {
        set_property PROGRAM.FILES [list [file normalize startup.mcs]] $mem
        set_property PROGRAM.ADDRESS_RANGE use_file $mem
        set_property PROGRAM.ERASE 1 $mem
        set_property PROGRAM.CFG_PROGRAM 1 $mem
        set_property PROGRAM.VERIFY 1 $mem
        program_hw_cfgmem -hw_cfgmem $mem
        puts "PROGRAM VERIFY OK"
    }
}
if {$action ne "backup"} {
    boot_hw_device $chip
    after 3000
    refresh_hw_device -update_hw_probes false $chip
    set done [get_property REGISTER.IR.BIT5_DONE $chip]
    set crc [get_property REGISTER.CONFIG_STATUS.BIT00_CRC_ERROR $chip]
    puts "FLASH BOOT DONE=$done CRC_ERROR=$crc"
    if {$done ne "1" || $crc ne "0"} {error "Flash boot failed"}
}
