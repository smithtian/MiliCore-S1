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
