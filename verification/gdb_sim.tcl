run 4 us
proc transfer {cmd} {
    if {$cmd ne "000000000000"} {
        add_force /gdb_tb/command -radix hex $cmd -cancel_after 10ns
        run 10 ns
    }
    run 300 ns
    return [get_value -radix hex /gdb_tb/status]
}
source ../../scripts/gdb_link.tcl
