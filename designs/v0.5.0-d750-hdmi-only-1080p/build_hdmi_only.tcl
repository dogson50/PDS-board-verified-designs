set project_dir [file dirname [file normalize [info script]]]
cd $project_dir
create_project [file join $project_dir hdmi_in2out.pds] -project_type rtl -force -syn_tool ads -in_process
set_option max_threads 16
add_design "source/cdc/async_fifo_gray.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/hdmi_loop.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/iic_dri.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ms72xx_ctl.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ms7200_ctl.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ms7210_ctl.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ddr/DMA4DDR_ctrl_v1.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ddr/dma_stream_packer.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ddr/RFIFO_VIDEO.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ddr/RFIFOdma_v1.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ddr/sfifo.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ddr/uiFDMA.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ddr/uisetvbuf.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ddr/WFIFO_VIDEO.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/ddr/WFIFOdma_v1.v" -library work -verilog
add_design "source/hdmi_in2out_top.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/colorbar_gen.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/hdmi_readout.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_alu.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_csr.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_csr_regfile.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_decode.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_decoder.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_defs.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_divider.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_exec.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_fetch.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_frontend.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_issue.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_lsu.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_mmu.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_multiplier.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_npc.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_pipe_ctrl.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_regfile.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_trace_sim.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_xilinx_2r1w.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/riscv_core.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_alu_predecode.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core/biriscv_refill_predecode.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/tcm_axi/dport_axi.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/tcm_axi/dport_mux.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/tcm_axi/riscv_tcm_top.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/tcm_axi/tcm_mem.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/tcm_axi/tcm_mem_pmem.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/tcm_axi/tcm_mem_ram.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/dcache.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/dcache_axi.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/dcache_axi_axi.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/dcache_core.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/dcache_core_data_ram.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/dcache_core_tag_ram.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/dcache_if_pmem.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/dcache_mux.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/dcache_pmem_mux.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/icache.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/icache_data_ram.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/icache_tag_ram.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cache_axi/riscv_top.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/competition/competition_peripherals.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/competition/competition_top.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/cpu_subsystem.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/soc_interconnect.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/soc_boot_sram.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/Imemory_subsystem.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/Dmemory_subsystem.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/cpu_ddr_storage_subsystem.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/axi32_dma_axis_adapter.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/soc_axi_addr_decoder.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/soc_axi_master_mux.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/uart/uart_rx_phy.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/uart/uart_tx_phy.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/uart/uart_tx_arbiter.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/uart/uart_remote_entry.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/uart/uart_loader.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/uart/soc_uart_axi.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/axi32_loader_write_adapter.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/soc_peripheral_subsystem.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/sd/sdcmd_ctrl.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/sd/sd_sectors_high.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/sd/AXI2SD.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/sd_dma_axis_writer.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cdc/axi_cdc_channel.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cdc/axi32_async_cdc.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cdc/cpu_axi_quiesce_ctrl.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc/axi32_sync_drain_port.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/l2/l2_cache_core.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/l2/l2_line_axi_bridge.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/l2/l2_axi_unified.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/ipcore/cpu170_pll/cpu170_pll.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/common/bbl_fifo.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/compute/bbl_gemm_engine.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/compute/bbl_mesh_16x16.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/control/bbl_bank_scoreboard.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/control/bbl_bank_scoreboard_masked.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/control/bbl_layer_microsequencer.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/conv/bbl_im2col_engine128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/dma/bbl_load_engine64.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/dma/bbl_store_engine64.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/memory/bbl_banked_scratchpad.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/memory/bbl_dma64_spad_arbiter.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/memory/bbl_spad_bank_128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/memory/bbl_spad_lane64_tdp.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/pool/bbl_pool_engine128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/post/bbl_npu_yolo_post_candidate.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/post/bbl_post_engine128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/post/post_class_argmax80.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/post/post_dfl16_balanced.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/post/post_dfl16_pipeline.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/post/post_tile_ram128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/preprocess/bbl_preprocess_packer128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/preprocess/bbl_preprocess_plane128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/preprocess/bbl_preprocess_resize_bilinear.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/preprocess/bbl_preprocess_tiled_plane128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/tensor/bbl_requant_engine128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/tensor/bbl_route_engine128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/tensor/bbl_tensor_alu_engine128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/tensor/bbl_upsample_engine128.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/top/bbl_npu_core.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/top/bbl_npu_r2_core.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/top/bbl_npu_r3_cnn_system.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/top/bbl_npu_r3_core.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/top/bbl_npu_r3_integrated_top.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/rtl/top/bbl_npu_r3_tiled_cnn_system.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/soc/npu_native_tensor_engine.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/pf26/soc/npu_tensor_view_engine.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/integration/npu_engine_subsystem.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/integration/npu_subsystem.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/integration/npu_shared_dma.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/integration/npu_mmio_cdc.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/integration/npu_soc_endpoint.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/npu/integration/npu50_pll.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/d2el/VexiiRiscv.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/d2el/D2elAxiMerge.v" -library work -verilog
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/d2el/D2elCpuAxi.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/d2el/d2el_axi64_l2_bridge.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/d2el/d2el_l2_maint_csr.sv" -library work
add_design "source/hdmi_in_w0_adapter.sv" -library work
add_design "source/rst_sync_hold_only.sv" -library work
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/ipcore/pll/pll.idf" -library pll
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/ipcore/ddr3_bist/ddr3_bist.idf" -library ddr3_bist
add_design "soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/ipcore/ref_clock/ref_clock.idf" -library ref_clock
add_constraint "reference_d750_clean/designs/v0.4.0-d750-d715-cpu170/project/main170.fdc"
add_constraint "reference_d750_clean/designs/v0.4.0-d750-d715-cpu170/project/D635_GSHARE_DECONGESTION.fdc"
add_constraint "hdmi_in2out.fdc"
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option -options {top_module {hdmi_in2out_top} top_library {work} include_path {soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/cpu/core soc/D715_D635_CPU170_BUS170_NPU0_CONTROL/snapshot/source/soc} verilog_standard {SystemVerilog} loop_limit {8192}} [get_filesets design_1]
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 16
set_option -options {top_module {hdmi_in2out_top} top_library {work} verilog_standard {SystemVerilog} loop_limit {8192}} [get_filesets design_1]
# Match the frozen D750 reference implementation strategy. These options
# affect synthesis and P&R quality only; RTL, pins and IP remain unchanged.
set_option -options {fanout_guide {64} max_path {1000} nworst {1} retiming {true}} [get_actions synthesize -of_objects [get_tasks syn_1]]
set_option -options {strategy {0}} [get_tasks pnr_1]
set_option -options {gplace_seed {5} gplace_times {1} saved_outcome {1} parallel {1} generate_bitstream {false}} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode {normal} plc_decongestion {1} refineplacement_iteration {50} dispose_dram_prior {Disable} dispose_carrychain_prior {Disable} optimize_dp_recovery {true} optimize_rp_recovery {true} planning_before_place {Enable}} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode {normal} optimize_routing_recovery {true}} [get_actions route -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {syn_1}] -to_action synthesize
wait_on_tasks [get_tasks {syn_1}] -to_action synthesize
launch_tasks [get_tasks {pnr_1}] -to_action dev_map
wait_on_tasks [get_tasks {pnr_1}] -to_action dev_map
launch_tasks [get_tasks {pnr_1}] -to_action place
wait_on_tasks [get_tasks {pnr_1}] -to_action place
launch_tasks [get_tasks {pnr_1}] -to_action route
wait_on_tasks [get_tasks {pnr_1}] -to_action route
launch_tasks [get_tasks {pnr_1}] -to_action route_optimize
wait_on_tasks [get_tasks {pnr_1}] -to_action route_optimize
set_option -options {nworst {8} max_path {80} report_max_skew {true}} [get_actions report_timing -of_objects [get_tasks pnr_1]]
launch_tasks [get_tasks {pnr_1}] -to_action report_timing
wait_on_tasks [get_tasks {pnr_1}] -to_action report_timing
launch_tasks [get_tasks {pnr_1}] -to_action gen_bit_stream
wait_on_tasks [get_tasks {pnr_1}] -to_action gen_bit_stream
puts "D750_FULL_BUILD_DONE"
exit
