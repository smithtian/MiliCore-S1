# Offline sensitivity check only. Do not change the on-board oscillator or bitstream.
open_checkpoint board.dcp
foreach period {20.000 13.333 10.000} {
    # The MMCM scales the external clock by 1.5. Apply the hypothetical
    # period to the internal net only, leaving the input clock unchanged.
    create_clock -name sweep -period $period [get_pins pll/CLKOUT0]
    report_timing_summary -file sweep_$period.rpt
    set path [get_timing_paths -max_paths 1 -delay_type max]
    puts "SWEEP period=$period slack=[get_property SLACK $path] from=[get_property STARTPOINT_PIN $path] to=[get_property ENDPOINT_PIN $path]"
}
