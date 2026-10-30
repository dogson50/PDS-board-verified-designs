open_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/constrained/capacity_soc.pds}
open_design -action place
source {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/constrained/constraints/cdc_boundaries.fdc}
source {A:/PDS-D750-p125-c10-integration-20261028/experiments/vision_closure_r1/implementation_r1/constrained/constraints/irq_boundary.fdc}
save_constraints
save_project
puts "CLOSURE_SAVE_ONLY_COMPLETE"
exit
