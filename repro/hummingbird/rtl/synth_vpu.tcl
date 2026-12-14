# synth_vpu.tcl
#
# Out-of-context synthesis + implementation of hb_vpu for xczu9eg-ffvb1156-2-e
# at a 300 MHz (3.333 ns) target, with utilization and timing reports.
#
#   vivado -mode batch -source repro/hummingbird/rtl/synth_vpu.tcl \
#          -log build/repro/hummingbird/vpu/synth/vivado.log \
#          -journal build/repro/hummingbird/vpu/synth/vivado.jou
#
# Reports land in <repo>/build/repro/hummingbird/vpu/synth.  Set the
# environment variable VPU_SYNTH_ONLY=1 to stop after opt_design (no place and
# route); the default runs the full OOC flow so the reported Fmax is real.
#
# Timing is never relaxed to make the target pass: the achieved Fmax is
# derived from the worst slack of the constrained clock, whichever way it goes.

set part     xczu9eg-ffvb1156-2-e
set period   3.333
set rtl_dir  [file normalize [file dirname [info script]]]
set root_dir [file normalize [file join $rtl_dir "../../.."]]
set outdir   [file join $root_dir "build/repro/hummingbird/vpu/synth"]
file mkdir $outdir

puts "VPU_SYNTH part=$part period_ns=$period outdir=$outdir"

read_verilog -sv [file join $rtl_dir hb_dsp_mac4.sv]
read_verilog -sv [file join $rtl_dir hb_vpu.sv]

synth_design -top hb_vpu -part $part -mode out_of_context -flatten_hierarchy full

create_clock -name clk -period $period [get_ports clk]
set non_clk_in [get_ports -filter {NAME != "clk"}]
set_input_delay  -clock clk 0.000 $non_clk_in
set_output_delay -clock clk 0.000 [all_outputs]

opt_design

if {[info exists ::env(VPU_SYNTH_ONLY)]} {
  puts "VPU_SYNTH phase=synth_only"
} else {
  place_design
  route_design
}

report_utilization -hierarchical -file [file join $outdir utilization_hier.rpt]
report_utilization -file [file join $outdir utilization.rpt]
report_timing_summary -delay_type max -max_paths 10 -report_unconstrained \
    -file [file join $outdir timing_summary.rpt]
report_timing -delay_type max -max_paths 5 -nworst 5 \
    -file [file join $outdir timing_paths.rpt]
report_clocks -file [file join $outdir clocks.rpt]
if {![info exists ::env(VPU_SYNTH_ONLY)]} {
  write_checkpoint -force [file join $outdir hb_vpu_routed.dcp]
}

# ---------------------------------------------------------------------------
# Machine-readable summary
# ---------------------------------------------------------------------------
set path [get_timing_paths -delay_type max -max_paths 1 -nworst 1 -quiet]
if {[llength $path] == 0} {
  puts "VPU_SYNTH_ERROR no timing path found"
} else {
  set wns      [get_property SLACK           $path]
  set startpin [get_property STARTPOINT_PIN  $path]
  set endpin   [get_property ENDPOINT_PIN    $path]
  set levels   [get_property LOGIC_LEVELS    $path]
  set dpath    [get_property DATAPATH_DELAY  $path]
  puts [format "VPU_SYNTH_WNS_NS=%.4f" $wns]
  puts [format "VPU_SYNTH_FMAX_MHZ=%.2f" [expr {1000.0 / ($period - $wns)}]]
  puts "VPU_SYNTH_CRIT_START=$startpin"
  puts "VPU_SYNTH_CRIT_END=$endpin"
  puts "VPU_SYNTH_CRIT_LEVELS=$levels"
  puts [format "VPU_SYNTH_CRIT_DATAPATH_NS=%.4f" $dpath]
}

puts "VPU_SYNTH_DSP_CELLS=[llength [get_cells -hier -quiet -filter {REF_NAME =~ DSP48E2*}]]"
puts "VPU_SYNTH_FF_CELLS=[llength [get_cells -hier -quiet -filter {REF_NAME =~ FD*}] ]"
puts "VPU_SYNTH_UTIL_BEGIN"
puts [report_utilization -return_string]
puts "VPU_SYNTH_UTIL_END"
puts "VPU_SYNTH_DONE"
