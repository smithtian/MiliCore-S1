# Bundled-data four-phase handshake, not a blanket clock-domain exception.
# held and response are registered together with request / ack respectively.
# The destination checks the second synchronizer stage before capturing.
# Even with coincident edges, capture is at least TWO destination periods
# later. Give setup ONE extra period and retain the original hold check.
foreach bank {held response} {
    set src [get_cells -hier -filter "NAME =~ bridge/${bank}_reg* && IS_SEQUENTIAL"]
    if {![llength $src]} {error "Missing DDR handshake payload registers: $bank"}
    set_multicycle_path 2 -setup -end -from $src
    set_multicycle_path 1 -hold -end -from $src
}

# Gray pointers and status enter 2-stage synchronizers. Bound routing
# to less than one RGMII period without imposing a phase relationship.
set eth [get_clocks -quiet eth_rx]
if {[llength $eth]} {
    set sys [get_clocks -of_objects [get_pins pll/CLKOUT0]]
    foreach reg {h0 e0 t0 rr} {
        set first [get_cells -hier -filter "NAME =~ lan/mac/${reg}_reg* && IS_SEQUENTIAL"]
        if {![llength $first]} {error "No ETH synchronizer $reg"}
        set origin $sys
        if {$reg in {h0 e0}} {set origin $eth}
        set_max_delay -from $origin -to $first -datapath_only 7.5
    }
}
