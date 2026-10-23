create_project {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/D750_LCD_TOUCH.pds} -project_type rtl -force -syn_tool ads -in_process
set_arch -family Logos2 -device PG2L200H -speedgrade -6 -package FBB676
set_option max_threads 8
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/hdmi_loop.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/iic_dri.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ms72xx_ctl.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ms7200_ctl.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ms7210_ctl.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ddr/DMA4DDR_ctrl_v1.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ddr/dma_stream_packer.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ddr/RFIFO_VIDEO.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ddr/RFIFOdma_v1.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ddr/sfifo.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ddr/uiFDMA.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ddr/uisetvbuf.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ddr/WFIFO_VIDEO.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ddr/WFIFOdma_v1.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/colorbar2hdmi_ddr_test.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/colorbar_gen.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/hdmi_readout.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/arp_cache.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/arp_mac_top.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/arp_rx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/arp_tx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/crc32_gen.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/icmp.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/ip_layer.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/ip_rx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/ip_tx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/ip_tx_mode.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/mac_layer.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/mac_rx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/mac_tx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/mac_tx_mode.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/rgmii_interface.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/udp_ip_mac_top.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/udp_layer.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/udp_rx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/udp_tx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/mdio_ctrl.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/mdio_master_driver.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet/async_fifo_gray.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/ipcore/udp_shift_register/rtl/ipm_distributed_sdpram_v1_3_udp_shift_register.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/ipcore/udp_shift_register/rtl/ipm_distributed_shiftregister_v1_4_udp_shift_register.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/ipcore/udp_shift_register/udp_shift_register.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_alu.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_csr.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_csr_regfile.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_decode.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_decoder.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_defs.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_divider.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_exec.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_fetch.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_frontend.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_issue.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_lsu.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_mmu.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_multiplier.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_npc.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_pipe_ctrl.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_regfile.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_trace_sim.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_xilinx_2r1w.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/riscv_core.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_alu_predecode.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core/biriscv_refill_predecode.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/tcm_axi/dport_axi.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/tcm_axi/dport_mux.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/tcm_axi/riscv_tcm_top.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/tcm_axi/tcm_mem.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/tcm_axi/tcm_mem_pmem.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/tcm_axi/tcm_mem_ram.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/dcache.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/dcache_axi.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/dcache_axi_axi.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/dcache_core.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/dcache_core_data_ram.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/dcache_core_tag_ram.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/dcache_if_pmem.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/dcache_mux.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/dcache_pmem_mux.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/icache.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/icache_data_ram.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/icache_tag_ram.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cache_axi/riscv_top.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/competition/competition_peripherals.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/competition/competition_top.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/cpu_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/soc_interconnect.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/soc_boot_sram.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/Imemory_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/Dmemory_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/cpu_ddr_storage_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/axi32_dma_axis_adapter.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/soc_axi_addr_decoder.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/soc_axi_master_mux.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/uart/uart_rx_phy.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/uart/uart_tx_phy.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/uart/uart_tx_arbiter.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/uart/uart_remote_entry.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/uart/uart_loader.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/uart/soc_uart_axi.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/axi32_loader_write_adapter.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/soc_peripheral_subsystem.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/sd/sdcmd_ctrl.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/sd/sd_sectors_high.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/sd/AXI2SD.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/sd_dma_axis_writer.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cdc/axi_cdc_channel.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cdc/axi32_async_cdc.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cdc/cpu_axi_quiesce_ctrl.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/axi32_sync_drain_port.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/l2/l2_cache_core.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/l2/l2_line_axi_bridge.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/l2/l2_axi_unified.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/ipcore/pll/pll.idf} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/ipcore/ddr3_bist/ddr3_bist.idf} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/ipcore/ref_clock/ref_clock.idf} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/ipcore/icmp_rx_ram_8_256/icmp_rx_ram_8_256.idf} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/d750_175/cpu175_pll.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/common/bbl_fifo.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/compute/bbl_gemm_engine.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/compute/bbl_mesh_16x16.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/control/bbl_bank_scoreboard.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/control/bbl_bank_scoreboard_masked.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/control/bbl_layer_microsequencer.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/conv/bbl_im2col_engine128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/dma/bbl_load_engine64.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/dma/bbl_store_engine64.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/memory/bbl_banked_scratchpad.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/memory/bbl_dma64_spad_arbiter.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/memory/bbl_spad_bank_128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/memory/bbl_spad_lane64_tdp.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/pool/bbl_pool_engine128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/post/bbl_npu_yolo_post_candidate.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/post/bbl_post_engine128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/post/post_class_argmax80.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/post/post_dfl16_balanced.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/post/post_dfl16_pipeline.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/post/post_tile_ram128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/preprocess/bbl_preprocess_packer128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/preprocess/bbl_preprocess_plane128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/preprocess/bbl_preprocess_resize_bilinear.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/preprocess/bbl_preprocess_tiled_plane128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/tensor/bbl_requant_engine128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/tensor/bbl_route_engine128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/tensor/bbl_tensor_alu_engine128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/tensor/bbl_upsample_engine128.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/top/bbl_npu_core.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/top/bbl_npu_r2_core.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/top/bbl_npu_r3_cnn_system.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/top/bbl_npu_r3_core.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/top/bbl_npu_r3_integrated_top.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/rtl/top/bbl_npu_r3_tiled_cnn_system.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/soc/npu_native_tensor_engine.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/pf26/soc/npu_tensor_view_engine.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/integration/npu_engine_subsystem.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/integration/npu_subsystem.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/integration/npu_shared_dma.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/integration/npu_mmio_cdc.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/integration/npu_soc_endpoint.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/npu/integration/npu50_pll.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/d2el/VexiiRiscv.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/d2el/D2elAxiMerge.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/d2el/D2elCpuAxi.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/d2el/d2el_axi64_l2_bridge.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/d2el/d2el_l2_maint_csr.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/soc_irq_controller.v} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/soc_touch_irq.v} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc/soc_machine_timer.v} -library work
# B044 remote-camera RGMII/UDP/R0 mirror path and frame admission.
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/pc_w0_admission.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/gmii_rx_stage.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/gmii_fcs_monitor.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/gmii_packet_slot_cdc.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/gmii_mac_packet_filter.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/pgl_rgmii_rx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/pc_video_udp_rx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/ethernet_r0_return.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/ethernet_video_link.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/r0_mirror_tap.sv} -library work
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/pgl_rgmii_r0_mirror_tx.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/mdio_clause22_master.v} -library work -verilog
add_design {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/imports/b044/ethernet/rtl8211f_mdio_init.v} -library work -verilog
add_constraint {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/main175_npu.fdc}
add_constraint {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/D635_GSHARE_DECONGESTION.fdc}
add_constraint {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/lcd_touch_pins.fdc}
set_option -options {top_module d750_b044_lcd_touch_integration include_path {{A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/cpu/core} {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/ethernet} {A:/PDS-D750-175-camera-touch/designs/v0.6.0-d750-175-camera-touch-integration/project/snapshot/source/soc}} verilog_standard SystemVerilog loop_limit 8192} [get_filesets design_1]
launch_tasks [get_tasks syn_1] -to_action compile
wait_on_tasks [get_tasks syn_1] -to_action compile
set_option -options {top_module d750_b044_lcd_touch_integration top_library work} [get_filesets design_1]
set_option -options {fanout_guide 64 max_path 1000 nworst 1 retiming true} [get_actions synthesize -of_objects [get_tasks syn_1]]
launch_tasks [get_tasks syn_1] -to_action synthesize
wait_on_tasks [get_tasks syn_1] -to_action synthesize
puts D750_LCD_SYNTH_DONE
save_project
if {![info exists ::env(XINGSHU_PDS_STAGE)] || $::env(XINGSHU_PDS_STAGE) eq "synth"} {exit}
set_option -options {strategy 0} [get_tasks pnr_1]
set_option -options {gplace_seed 5 gplace_times 1 saved_outcome 1 parallel 1 generate_bitstream false} [get_actions pnr -of_objects [get_tasks pnr_1]]
set_option -options {mode normal plc_decongestion 1 refineplacement_iteration 50 dispose_dram_prior Disable dispose_carrychain_prior Disable optimize_dp_recovery true optimize_rp_recovery true planning_before_place Enable} [get_actions place -of_objects [get_tasks pnr_1]]
set_option -options {route_mode normal optimize_routing_recovery true} [get_actions route -of_objects [get_tasks pnr_1]]
set_option -options {fix_hold_violation_in_route TRUE fix_hold_violation_threshold_for_clock_path_cross_srb 100 fix_hold_violation_threshold_for_clk_tree 50} [get_actions route_optimize -of_objects [get_tasks pnr_1]]
foreach action {dev_map place route route_optimize report_timing} {
    if {$action eq "report_timing"} {
        set_option -options {max_path 1000 nworst 1 report_max_skew true report_exception true} [get_actions report_timing -of_objects [get_tasks pnr_1]]
    }
    launch_tasks [get_tasks pnr_1] -to_action $action
    wait_on_tasks [get_tasks pnr_1] -to_action $action
    puts "D750_LCD_${action}_DONE"
    save_project
}
puts D750_LCD_ROUTED_REPORTS_DONE
save_project
exit
