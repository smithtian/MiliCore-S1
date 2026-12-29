# Source from a fresh Vivado Tcl session. No actions until mc::connect.
namespace eval mc {
    variable lookup [file join [file dirname [file normalize [info script]]] symbol.py]
    variable target {}
    variable oldfreq {}
    variable ops {status 0 halt 1 resume 2 step 3 break 4 clear 5 read 6 write 7 pc 8 jump 9}
}
proc mc::disconnect {} {
    variable target
    variable oldfreq
    if {$target ne {}} {
        if {[get_property IS_OPENED $target]} {close_hw_target $target}
        if {$oldfreq ne {}} {set_property PARAM.FREQUENCY $oldfreq $target}
        set target {}
        set oldfreq {}
    }
}
proc mc::connect {} {
    variable target
    variable oldfreq
    if {$target ne {}} {error "Already connected"}
    open_hw_manager
    if {![llength [get_hw_servers -quiet]]} {connect_hw_server -url localhost:3121}
    set cable [get_hw_targets -quiet */Digilent/*]
    if {[llength $cable]!=1 || [get_property IS_OPENED $cable]} {
        error "Expected one closed Digilent cable"
    }
    current_hw_target $cable
    set oldfreq [get_property PARAM.FREQUENCY $cable]
    set target $cable
    if {[catch {
        set_property PARAM.FREQUENCY 1000000 $cable
        open_hw_target -jtag_mode on $cable
        set freq [get_property PARAM.FREQUENCY $cable]
        if {![string is integer -strict $freq] || $freq<=0 || $freq>1000000} {
            error "Unsupported JTAG frequency"
        }
        run_state_hw_jtag RESET
        # Single XC7A35T. Reset selects IDCODE. Require zeros shifted in after it.
        set id [mc::hex [scan_dr_hw_jtag 64 -tdi 0]]
        if {($id & 0xffffffff0fffffff)!=0x0362d093} {error "Unexpected JTAG chain"}
        scan_ir_hw_jtag 6 -tdi 02
        set result [mc::cmd status]
    } msg]} {
        mc::disconnect
        error $msg
    }
    return $result
}
proc mc::hex {s} {
    if {![regexp -nocase {^(?:0x)?([0-9a-f]+)$} [string trim $s] -> h]} {error "Malformed TDO"}
    return [expr {[scan $h %llx]}]
}
proc mc::scan56 {packet} {
    variable target
    if {$target eq {}} {error "Run mc::connect first"}
    set v [mc::hex [scan_dr_hw_jtag 56 -tdi $packet]]
    if {($v >> 44)!=0x150} {error "No MiliCore v1.5 USER1 signature"}
    return $v
}
# Mask is a bit per hart. read/write take a register number. break/jump take a PC.
proc mc::cmd {name args} {
    variable ops
    set op [dict get $ops $name]
    set n [lindex {0 1 1 1 2 1 2 3 1 2} $op]
    if {[llength $args]!=$n} {error "Expected $n arguments for $name"}
    foreach v $args {
        if {![string is wideinteger -strict $v] || $v<0 || $v>0xffffffff} {error "Invalid number"}
    }
    set index 0
    set data 0
    if {$op} {
        set mask [lindex $args 0]
        if {$mask<1 || $mask>15} {error "Hart mask must be 1..15"}
        if {$op in {6 8} && ($mask & ($mask-1))} {error "Read one hart at a time"}
        if {$op in {6 7}} {
            set index [lindex $args 1]
            if {$index>31 || ($op==7 && $index==0)} {error "Invalid register"}
        }
        if {$op in {4 7 9}} {set data [lindex $args end]}
        if {$op in {4 9} && ($data & 3)} {error "PC must be 4-byte aligned"}
    }
    set v [mc::scan56 0]
    if {$op} {
        if {$op!=1 && (($v>>32) & $mask)!=$mask} {error "Halt selected harts first"}
        mc::scan56 [format d5%x%x%02x%08x $op $mask $index $data]
        set v [mc::scan56 0]
        if {$op in {1 3}} {
            for {set i 0} {(($v>>32) & $mask)!=$mask} {incr i} {
                if {$i>=100} {error "Halt timeout"}
                after 1
                set v [mc::scan56 0]
            }
        }
        if {$op in {6 8}} {return [format 0x%08x [expr {$v & 0xffffffff}]]}
    }
    return [format "halted=0x%x reasons=0x%02x" [expr {($v>>32)&15}] [expr {($v>>36)&255}]]
}

proc mc::symbol {elf query} {
    variable lookup
    return [exec python -I $lookup [file normalize $elf] $query]
}
