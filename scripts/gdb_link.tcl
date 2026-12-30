# One outgoing loopback connection. Never evaluate received Tcl.
set port 3334
if {[info exists ::env(MILICORE_LINK_PORT)]} {set port $::env(MILICORE_LINK_PORT)}
set channel [socket 127.0.0.1 $port]
fconfigure $channel -translation lf -buffering line
puts $channel MC16
while {[gets $channel packet]>=0} {
    if {![regexp {^[0-9a-f]{12}$} $packet]} {error "Invalid command frame"}
    puts $channel [transfer $packet]
}
close $channel
