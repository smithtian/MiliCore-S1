# XSDB, MA703FA35T only. Passive SAMPLE per xc7a35t_fgg484.bsd.
connect
set chain [jtag targets]
if {[regexp -all {xc7a35t \(idcode 0362d093 irlen 6} $chain]!=1} {
    error "Expected one XC7A35T"
}
jtag targets -set -filter {name == "xc7a35t"}
set seq [jtag sequence]
$seq irshift -state IDLE -integer 6 1
$seq drshift -state IDLE -capture -tdi 0 812
$seq irshift -state IDLE -integer 6 63
set states {}
for {set i 0} {$i<100} {incr i} {
    set bits [$seq run -bits -single]
    # XSDB 2021.1 pads the final byte to 816 bits.
    if {[string length $bits] ni {812 816}} {error "Unexpected scan length"}
    set led ""
    foreach cell {668 665 674 671} {append led [string index $bits $cell]}
    dict incr states $led
    after 7
}
puts "LED1..4 sample counts: $states"
foreach pattern {1000 1001 1010 1011} {
    if {![dict exists $states $pattern]} {error "Missing LED state $pattern"}
}
if {[dict size $states]!=4} {error "Check LED1 completion / LED2 failure"}
puts "PASS million-round flag, no error flag, both heartbeats"
