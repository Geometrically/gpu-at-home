# Windows defaults to 2 threads; most Vivado algorithms scale to 8
set_param general.maxThreads 8

set top quine
set part xc7a100tcsg324-1

# Paths are relative to build/, where build.bat launches Vivado
proc find_sv {dir} {
    set files [glob -nocomplain -directory $dir *.sv]
    foreach sub [glob -nocomplain -directory $dir -types d *] {
        lappend files {*}[find_sv $sub]
    }
    return $files
}
# Packages must be compiled before the modules that import them
set pkgs {}
set mods {}
foreach f [find_sv ../rtl] {
    if {[string match *_pkg.sv [file tail $f]]} {lappend pkgs $f} else {lappend mods $f}
}
read_verilog -sv [concat $pkgs $mods]
read_xdc ../quine.xdc

synth_design -top $top -part $part
opt_design
place_design
route_design

report_timing_summary -file ./timing_summary.rpt
report_timing -max_paths 10 -file ./timing_paths.rpt
if {[get_property SLACK [get_timing_paths]] < 0} {
    puts "CRITICAL WARNING: timing not met, see build/timing_paths.rpt"
}

write_bitstream -force ./quine.bit

open_hw_manager
connect_hw_server
open_hw_target

set dev [lindex [get_hw_devices] 0]
current_hw_device $dev
set_property PROGRAM.FILE ./quine.bit $dev
program_hw_devices $dev
