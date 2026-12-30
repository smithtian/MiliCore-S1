source [file join [file dirname [info script]] debug.tcl]
proc transfer {cmd} {
    if {$cmd ne "000000000000"} {mc::scan56 d5$cmd}
    return [format %011llx [expr {[mc::scan56 0] & 0xfffffffffff}]]
}
mc::connect
set failed [catch {source [file join [file dirname [info script]] gdb_link.tcl]} msg]
mc::disconnect
if {$failed} {error $msg}
