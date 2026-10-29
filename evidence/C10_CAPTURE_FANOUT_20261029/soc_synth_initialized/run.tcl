create_project {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/soc_synth_initialized/capacity_soc.pds} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 16
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/hdmi_loop.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/iic_dri.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ms72xx_ctl.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ms7200_ctl.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ms7210_ctl.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ddr/DMA4DDR_ctrl_v1.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ddr/dma_stream_packer.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ddr/RFIFO_VIDEO.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ddr/RFIFOdma_v1.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ddr/sfifo.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ddr/uiFDMA.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ddr/uisetvbuf.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ddr/WFIFO_VIDEO.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ddr/WFIFOdma_v1.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/colorbar2hdmi_ddr_test_125.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/colorbar_gen.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/hdmi_readout.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/arp_cache.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/arp_mac_top.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/arp_rx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/arp_tx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/crc32_gen.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/icmp.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/ip_layer.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/ip_rx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/ip_tx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/ip_tx_mode.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/mac_layer.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/mac_rx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/mac_tx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/mac_tx_mode.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/rgmii_interface.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/udp_ip_mac_top.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/udp_layer.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/udp_rx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/udp_tx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/mdio_ctrl.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet/mdio_master_driver.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/ipcore/udp_shift_register/rtl/ipm_distributed_sdpram_v1_3_udp_shift_register.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/ipcore/udp_shift_register/rtl/ipm_distributed_shiftregister_v1_4_udp_shift_register.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/ipcore/udp_shift_register/udp_shift_register.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_alu.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_csr.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_csr_regfile.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_decode.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_decoder.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_defs.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_divider.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_exec.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_fetch.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_frontend.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_issue.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_lsu.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_mmu.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_multiplier.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_npc.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_pipe_ctrl.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_regfile.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_trace_sim.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_xilinx_2r1w.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/riscv_core.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_alu_predecode.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core/biriscv_refill_predecode.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/tcm_axi/dport_axi.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/tcm_axi/dport_mux.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/tcm_axi/riscv_tcm_top.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/tcm_axi/tcm_mem.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/tcm_axi/tcm_mem_pmem.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/tcm_axi/tcm_mem_ram.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/dcache.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/dcache_axi.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/dcache_axi_axi.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/dcache_core.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/dcache_core_data_ram.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/dcache_core_tag_ram.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/dcache_if_pmem.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/dcache_mux.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/dcache_pmem_mux.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/icache.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/icache_data_ram.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/icache_tag_ram.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cache_axi/riscv_top.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/competition/competition_peripherals.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/competition/competition_top.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/cpu_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/soc_interconnect.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/experiments/boot_read_ports_r1/soc_synth_initialized_r1/soc_boot_sram.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/Imemory_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/Dmemory_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/cpu_ddr_storage_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/axi32_dma_axis_adapter.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/soc_axi_addr_decoder.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/soc_axi_master_mux.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/uart/uart_rx_phy.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/uart/uart_tx_phy.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/uart/uart_tx_arbiter.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/uart/uart_remote_entry.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/uart/uart_loader.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/uart/soc_uart_axi.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/axi32_loader_write_adapter.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/soc_peripheral_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/sd/sdcmd_ctrl.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/sd/sd_sectors_high.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/sd/AXI2SD.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/sd_dma_axis_writer.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cdc/axi32_async_cdc.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cdc/cpu_axi_quiesce_ctrl.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/axi32_sync_drain_port.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/l2/l2_cache_core.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/l2/l2_line_axi_bridge.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/l2/l2_axi_unified.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/d750_125/cpu125_pll.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/integration/npu50_pll.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/d2el/VexiiRiscv.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/d2el/D2elAxiMerge.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/d2el/D2elCpuAxi.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/d2el/d2el_axi64_l2_bridge.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/d2el/d2el_l2_maint_csr.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/soc_irq_controller.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/soc_touch_irq.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc/soc_machine_timer.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/pc_w0_admission.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/gmii_rx_stage.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/gmii_fcs_monitor.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/gmii_packet_slot_cdc.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/gmii_mac_packet_filter.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/pgl_rgmii_rx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/pc_video_udp_rx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/ethernet_r0_return.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/ethernet_video_link.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/r0_mirror_tap.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/pgl_rgmii_r0_mirror_tx.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/mdio_clause22_master.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/imports/b044/ethernet/rtl8211f_mdio_init.v} -library work -verilog
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/ipcore/pll/pll.idf} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/ipcore/ddr3_bist/ddr3_bist.idf} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/ipcore/ref_clock/ref_clock.idf} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/ipcore/icmp_rx_ram_8_256/icmp_rx_ram_8_256.idf} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/async_fifo_gray.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/axi_cdc_channel.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/bbl_mac2_s8_apm.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/bbl_mac2_s8_exact.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/bbl_npu_yolo_post_candidate.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/npu_mmio_cdc.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_activation_mirror_packets.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_camera_reader.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_dma_read128.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_feature_mirror_packets_external.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_frozen_ingress.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_chain_app.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_cpu_endpoint.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_ddr_view4.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_descriptor.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_fabric.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_frontend.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_job.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_prefix_shared.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_retire.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_graph74_upsample.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_ingress_mirrors.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_linear_copy.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_mirror_storage_pool.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_mirror_writeback.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_native_write_mux.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_packet_merge.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_pool5_stream.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_post_stream.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_prefix_weights.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_quant_copy.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_raster_reader.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_residual_ddr.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_retire_channels.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_retire_pixels.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_rgb_frontend.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_rgb_window.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_runtime_mirror_external.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_runtime_weights.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_shared_compute4.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_sppf_stream.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_stream_fifo.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_stream_read_mux.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_unified_tagged_read_engine.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_upper_sppf_storage_pool.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/p125_window_gather4.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/experiments/capture_fanout_r1/soc_synth_initialized/P125AdaptiveCompute.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/post_dfl16_pipeline.sv} -library work
add_design {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/npu/p125_c10/post_tile_ram128.sv} -library work
add_constraint {A:/PDS-D750-p125-c10-integration-20261028/input/project/main150_npu_d_strict.fdc}
add_constraint {A:/PDS-D750-p125-c10-integration-20261028/input/project/D635_GSHARE_DECONGESTION.fdc}
add_constraint {A:/PDS-D750-p125-c10-integration-20261028/input/project/lcd_touch_pins.fdc}
set_option -options {top_module d750_b044_lcd_touch_integration include_path {{A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/cpu/core} {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/ethernet} {A:/PDS-D750-p125-c10-integration-20261028/input/project/snapshot/source/soc}} verilog_standard SystemVerilog loop_limit 8192 compiler_directives {SYNTHESIS=1}} [get_filesets design_1]
launch_tasks [get_tasks syn_1] -to_action compile
wait_on_tasks [get_tasks syn_1] -to_action compile
set_option -options {top_module d750_b044_lcd_touch_integration top_library work} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 1000 nworst 20 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize
save_project
exit
