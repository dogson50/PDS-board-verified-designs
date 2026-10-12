create_project {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/C09_NPU0_SOC.pds} -project_type rtl -force -syn_tool ads -in_process
set_option max_threads 16
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/hdmi_loop.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/iic_dri.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ms72xx_ctl.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ms7200_ctl.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ms7210_ctl.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ddr/DMA4DDR_ctrl_v1.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ddr/dma_stream_packer.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ddr/RFIFO_VIDEO.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ddr/RFIFOdma_v1.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ddr/sfifo.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ddr/uiFDMA.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ddr/uisetvbuf.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ddr/WFIFO_VIDEO.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ddr/WFIFOdma_v1.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/colorbar2hdmi_ddr_test.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/colorbar_gen.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/hdmi_readout.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/arp_cache.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/arp_mac_top.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/arp_rx.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/arp_tx.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/crc32_gen.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/icmp.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/ip_layer.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/ip_rx.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/ip_tx.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/ip_tx_mode.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/mac_layer.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/mac_rx.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/mac_tx.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/mac_tx_mode.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/rgmii_interface.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/udp_ip_mac_top.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/udp_layer.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/udp_rx.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/udp_tx.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/mdio_ctrl.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/mdio_master_driver.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet/async_fifo_gray.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/ipcore/udp_shift_register/rtl/ipm_distributed_sdpram_v1_3_udp_shift_register.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/ipcore/udp_shift_register/rtl/ipm_distributed_shiftregister_v1_4_udp_shift_register.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/ipcore/udp_shift_register/udp_shift_register.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_alu.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_branch_predictor.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_core.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_csr.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_csr_regfile.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_decode.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_decoder.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_divider.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_exec.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_fetch.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_issue.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_lsu.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_mmu.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_multiplier.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_pipe_ctrl.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core/riscv_regfile.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/tcm_axi/dport_axi.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/tcm_axi/dport_mux.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/tcm_axi/riscv_tcm_top.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/tcm_axi/tcm_mem.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/tcm_axi/tcm_mem_pmem.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/tcm_axi/tcm_mem_ram.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/dcache.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/dcache_axi.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/dcache_axi_axi.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/dcache_core.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/dcache_core_data_ram.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/dcache_core_tag_ram.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/dcache_if_pmem.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/dcache_mux.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/dcache_pmem_mux.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/icache.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/icache_data_ram.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/icache_tag_ram.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cache_axi/riscv_top.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/competition/competition_peripherals.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/competition/competition_top.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/cpu_subsystem.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/soc_interconnect.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/soc_boot_sram.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/Imemory_subsystem.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/Dmemory_subsystem.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/cpu_ddr_storage_subsystem.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/axi32_dma_axis_adapter.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/soc_axi_addr_decoder.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/soc_axi_master_mux.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/uart/uart_rx_phy.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/uart/uart_tx_phy.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/uart/uart_tx_arbiter.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/uart/uart_remote_entry.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/uart/uart_loader.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/uart/soc_uart_axi.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/axi32_loader_write_adapter.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/soc_peripheral_subsystem.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/sd/sdcmd_ctrl.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/sd/sd_sectors_high.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/sd/AXI2SD.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/sd_dma_axis_writer.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cdc/axi_cdc_channel.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cdc/axi32_async_cdc.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cdc/cpu_axi_quiesce_ctrl.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc/axi32_sync_drain_port.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/l2/l2_cache_core.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/l2/l2_line_axi_bridge.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/l2/l2_axi_unified.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/common/bbl_fifo.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/compute/bbl_gemm_engine.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/compute/bbl_mesh_16x16.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/control/bbl_bank_scoreboard.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/control/bbl_bank_scoreboard_masked.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/control/bbl_layer_microsequencer.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/conv/bbl_im2col_engine128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/dma/bbl_load_engine64.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/dma/bbl_store_engine64.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/memory/bbl_banked_scratchpad.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/memory/bbl_dma64_spad_arbiter.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/memory/bbl_spad_bank_128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/memory/bbl_spad_lane64_tdp.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/pool/bbl_pool_engine128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/post/bbl_npu_yolo_post_candidate.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/post/bbl_post_engine128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/post/post_class_argmax80.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/post/post_dfl16_balanced.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/post/post_dfl16_pipeline.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/post/post_tile_ram128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/preprocess/bbl_preprocess_packer128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/preprocess/bbl_preprocess_plane128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/preprocess/bbl_preprocess_resize_bilinear.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/preprocess/bbl_preprocess_tiled_plane128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/tensor/bbl_requant_engine128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/tensor/bbl_route_engine128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/tensor/bbl_tensor_alu_engine128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/tensor/bbl_upsample_engine128.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/top/bbl_npu_core.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/top/bbl_npu_r2_core.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/top/bbl_npu_r3_cnn_system.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/top/bbl_npu_r3_core.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/top/bbl_npu_r3_integrated_top.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/rtl/top/bbl_npu_r3_tiled_cnn_system.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/soc/npu_native_tensor_engine.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/pf26/soc/npu_tensor_view_engine.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/integration/npu_engine_subsystem.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/integration/npu_subsystem.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/integration/npu_shared_dma.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/integration/npu_mmio_cdc.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/integration/npu_soc_endpoint.sv} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/npu/integration/npu50_pll.v} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/ipcore/pll/pll.idf} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/ipcore/ddr3_bist/ddr3_bist.idf} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/ipcore/ref_clock/ref_clock.idf} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/ipcore/icmp_rx_ram_8_256/icmp_rx_ram_8_256.idf} -library work
add_design {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/ipcore/cpu200_pll/cpu200_pll.idf} -library work
add_constraint {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/main200.fdc}
add_constraint {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/sd_placement.fdc}
compile -top_module colorbar2hdmi_ddr_test -verilog_standard SystemVerilog -include_path {D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/cpu/core D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/ethernet D:/PDS_builds/C09_NPU_OPTIONAL_20261013/snapshot/source/soc}
set_option -options {top_module {colorbar2hdmi_ddr_test} top_library {work}} [get_filesets design_1]
synthesize -ads -max_path 1000 -nworst 1
puts "C09_NPU0_SYNTH_DONE"
save_project

set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 1 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 0 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal} [get_actions route -of_objects [get_tasks pnr_1]]
foreach action {dev_map place route route_optimize report_timing gen_bit_stream} {
    if {$action == "report_timing"} {
        set_option -options {nworst 1 max_path 1000 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
    }
    launch_tasks [get_tasks pnr_1] -to_action $action
    wait_on_tasks [get_tasks pnr_1] -to_action $action
    puts "C09_NPU0_${action}_DONE"
    save_project
}
puts "C09_NPU0_BIT_DONE"
