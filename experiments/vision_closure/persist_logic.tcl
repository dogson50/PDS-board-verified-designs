# UG990004 p63: FDC timing export requires -logic. No physical flow here.
open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/constrained/capacity_soc.pds}
open_design -action place
puts "CLOSURE_REOPENED_CONSTRAINTS"
source {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/constrained/constraints/cdc_boundaries.fdc}
source {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/constrained/constraints/irq_boundary.fdc}
export_timing_constraint -file {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/constrained/effective_logic.fdc} -logic
puts "CLOSURE_LOGIC_EXPORT_COMPLETE"
exit
