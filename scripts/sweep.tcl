# Offline sensitivity check only. Do not change the on-board oscillator or bitstream.
open_checkpoint board.dcp
foreach period {20.000 13.333 10.000} {
    create_clock -name sysclk -period $period [get_ports I_sysclk]
    report_timing_summary -file sweep_$period.rpt
    set path [get_timing_paths -max_paths 1 -delay_type max]
    puts "SWEEP period=$period slack=[get_property SLACK $path] from=[get_property STARTPOINT_PIN $path] to=[get_property ENDPOINT_PIN $path]"
}
