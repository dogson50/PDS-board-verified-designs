#!/usr/bin/env python3
"""Run the newly built FreeRTOS C10 application in the existing DDR model.

This is a bounded SIM_ONLY bring-up.  The testbench is copied into an
isolated run directory and its reset vector is pointed at the application's
linked DDR entry.  The app bytes are preloaded into the same AXI DDR model;
the production UART loader and board transport remain untouched.  A timeout
or a firmware Golden failure is evidence of the next missing contract, not a
PASS.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import time
from datetime import datetime
from pathlib import Path


GOLDEN = Path("A:/PDS-D750-c10-golden-inputs-20261028")
APP_LOCAL_OFFSET = 0x04300000  # CPU 0x84300000 minus 0x80000000, + DMA window base in fixture
CPU_PRIVATE_LOCAL_BASE = 0x04000000
CPU_PRIVATE_LOCAL_LIMIT = 0x04800000
APP_ADDRESS = 0x84300000


def wsl_path(path: Path) -> str:
    resolved = path.resolve()
    return "/mnt/" + resolved.drive[0].lower() + resolved.as_posix()[2:]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def byte_memh(binary: Path, output: Path, base: int) -> None:
    data = binary.read_bytes()
    with output.open("w", encoding="ascii", newline="\n") as stream:
        stream.write(f"@{base:08x}\n")
        stream.writelines(f"{byte:02x}\n" for byte in data)


def patched_sources(run: Path, app_memh: Path, fetch_trace: bool = False,
                    timer_trace: bool = False, trap_trace: bool = False,
                    fast_timer: bool = False, task_trace: bool = False,
                    c10_internal_diag: bool = False,
                    npu_job_source: Path | None = None,
                    npu_fifo_source: Path | None = None,
                    npu_upper_source: Path | None = None) -> Path:
    source_list = GOLDEN / "sim/work/c10_full74_20261028/sources.f"
    tb = GOLDEN / "sim/latest_c10/rtl_support/tb_graph74.sv"
    fixture = GOLDEN / "sim/latest_c10/rtl_support/shared_dma_fixture.sv"
    vexii = GOLDEN / "sim/latest_c10/rtl_support/VexiiRiscv.v"
    # The golden runner predates the production machine-timer integration.
    # Use the current worktree CPU/peripheral wrappers in this isolated run so
    # FreeRTOS timer MMIO follows the same address and response contract as the
    # candidate SoC.  These files are copied, never edited in place.
    production_soc = Path(__file__).resolve().parents[1] / "project/snapshot/source/soc"
    production_cpu = production_soc / "cpu_ddr_storage_subsystem.v"
    production_peripherals = production_soc / "soc_peripheral_subsystem.v"
    production_timer = production_soc / "soc_machine_timer.v"
    production_touch_irq = production_soc / "soc_touch_irq.v"
    production_irq_controller = production_soc / "soc_irq_controller.v"
    tb_copy = run / "tb_graph74_freertos.sv"
    fixture_copy = run / "shared_dma_fixture_app_preload.sv"
    vexii_copy = run / "VexiiRiscv_freertos.v"
    cpu_copy = run / "cpu_ddr_storage_subsystem_freertos.v"
    peripherals_copy = run / "soc_peripheral_subsystem_freertos.v"
    timer_copy = run / "soc_machine_timer.v"
    touch_irq_copy = run / "soc_touch_irq.v"
    irq_controller_copy = run / "soc_irq_controller.v"
    tb_text = tb.read_text(encoding="utf-8")
    needle = ".RESET_VECTOR_ADDR (32'h00002000)"
    if needle not in tb_text:
        raise RuntimeError("tb_graph74 reset-vector anchor changed")
    tb_text = tb_text.replace(needle, ".RESET_VECTOR_ADDR (32'h84300000)")
    # SIM_ONLY preloads the application directly and does not perform a UART
    # loader handshake. Keep the production drain/loader RTL and its verified
    # quiesce contract enabled; the legacy path waits for loader_cpu_run,
    # which the preload fixture does not drive.
    drain_anchor = ".CPU_SYNC_DRAIN_HALT(1)"
    if drain_anchor not in tb_text:
        raise RuntimeError("tb_graph74 CPU drain anchor changed")
    trap_anchor = ' always@(posedge ui_clk)if(rst_n&&cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg==4\'d9)$fatal(1,"CPU committed trap");'
    trap_probe = ''' integer sim_mmio_debug_count=0;
 always@(posedge ui_clk)if(rst_n)begin
  if(cpu.c_d_arvalid&&cpu.c_d_arready&&cpu.c_d_araddr[31:28]==4'h1&&sim_mmio_debug_count<8)begin
   $display("CPU_MMIO_READ pc=%h addr=%h",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_d_araddr);
   sim_mmio_debug_count=sim_mmio_debug_count+1;
  end
  if(cpu.c_d_awvalid&&cpu.c_d_awready&&cpu.c_d_awaddr[31:28]==4'h1&&sim_mmio_debug_count<8)begin
   $display("CPU_MMIO_WRITE pc=%h addr=%h data=%h strb=%h",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_d_awaddr,cpu.c_d_wdata,cpu.c_d_wstrb);
   sim_mmio_debug_count=sim_mmio_debug_count+1;
  end
 end
 integer sim_expected_ecall_count=0;
 always@(posedge ui_clk)if(rst_n&&cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg==4'd9)begin
  if(cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_exception && cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code==32'h0000000b) begin
   sim_expected_ecall_count=sim_expected_ecall_count+1;
  end else if(!cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_exception && cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code==32'h00000000 && cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_buffer_i_valid) begin
   sim_expected_timer_count=sim_expected_timer_count+1;
  end else begin
    $display("CPU_UNEXPECTED_TRAP pc=%h code=%h exception=%b tval=%h",cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_pc,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_exception,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_tval);
    $fatal(1,"CPU committed unexpected trap");
  end
 end'''
    trap_probe = trap_probe.replace(" integer sim_expected_ecall_count=0;", " integer sim_expected_ecall_count=0; integer sim_expected_timer_count=0;")
    if timer_trace:
        timer_probe = r'''
 integer sim_timer_trace_fd;
 integer sim_timer_trace_count=0;
 integer sim_c10_trace_count=0;
 reg [31:0] sim_last_cpu_aw_addr=32'h0;
 reg sim_last_cpu_aw_timer=1'b0;
 reg [31:0] sim_last_cpu_ar_addr=32'h0;
 reg sim_last_cpu_ar_npu=1'b0;
 reg sim_last_timer_irq=1'bx;
 initial begin sim_timer_trace_fd=$fopen("timer_trace.log","w"); end
 always@(posedge ui_clk)if(rst_n)begin
  if(cpu.c_d_awvalid&&cpu.c_d_awready)begin
   sim_last_cpu_aw_addr=cpu.c_d_awaddr;
   sim_last_cpu_aw_timer=(cpu.c_d_awaddr[31:12]==20'h10007);
   if(cpu.c_d_awaddr[31:12]==20'h10007)
    $fwrite(sim_timer_trace_fd,"TIMER_CPU_AW pc=%h addr=%h\n",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_d_awaddr);
   else if(cpu.c_d_awaddr[31:12]==20'h10003)
    $fwrite(sim_timer_trace_fd,"C10_CPU_AW pc=%h addr=%h\n",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_d_awaddr);
  end
  if(cpu.c_d_wvalid&&cpu.c_d_wready&&sim_last_cpu_aw_timer&&sim_timer_trace_count<256)begin
   $fwrite(sim_timer_trace_fd,"TIMER_CPU_W pc=%h addr=%h data=%h strb=%h\n",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,sim_last_cpu_aw_addr,cpu.c_d_wdata,cpu.c_d_wstrb);
   sim_timer_trace_count=sim_timer_trace_count+1;
  end
  if(cpu.c_d_arvalid&&cpu.c_d_arready&&
     (cpu.c_d_araddr[31:12]==20'h10007||cpu.c_d_araddr[31:12]==20'h10003))begin
   sim_last_cpu_ar_addr=cpu.c_d_araddr;
   sim_last_cpu_ar_npu=(cpu.c_d_araddr[31:12]==20'h10003);
   if(cpu.c_d_araddr[31:12]==20'h10007)$fwrite(sim_timer_trace_fd,"TIMER_CPU_AR pc=%h addr=%h\n",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_d_araddr);
   else $fwrite(sim_timer_trace_fd,"C10_CPU_AR pc=%h addr=%h\n",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_d_araddr);
  end
  if(cpu.c_d_rvalid&&cpu.c_d_rready&&sim_last_cpu_ar_npu)
   $fwrite(sim_timer_trace_fd,"C10_CPU_R pc=%h addr=%h data=%h resp=%b\n",cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,sim_last_cpu_ar_addr,cpu.c_d_rdata,cpu.c_d_rresp);
  if(cpu.machine_timer_irq!==sim_last_timer_irq)begin
   $fwrite(sim_timer_trace_fd,"TIMER_IRQ tick=%0d machine_irq=%b cpu_timer_irq=%b mtip=%b mtie=%b\n",sim_timer_trace_count,cpu.machine_timer_irq,cpu.cpu_timer_irq,cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_ip_mtip,cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_ie_mtie);
   sim_last_timer_irq=cpu.machine_timer_irq;
  end
  if(cpu.npu_wr_valid_o&&cpu.npu_wr_ready_i&&sim_c10_trace_count<256)begin
   $fwrite(sim_timer_trace_fd,"C10_NPU_WRITE tick=%0d addr=%h data=%h\n",sim_c10_trace_count,cpu.npu_wr_addr_o,cpu.npu_wr_data_o);
   sim_c10_trace_count=sim_c10_trace_count+1;
  end
  if(cpu.npu_rd_valid_o&&cpu.npu_rd_ready_i&&sim_c10_trace_count<256)
   $fwrite(sim_timer_trace_fd,"C10_NPU_READ tick=%0d addr=%h\n",sim_c10_trace_count,cpu.npu_rd_addr_o);
 end
'''
        trap_probe = trap_probe.replace(" integer sim_expected_ecall_count=0;",
                                        timer_probe + " integer sim_expected_ecall_count=0;")
    if trap_trace:
        trap_probe_extra = r'''
 integer sim_trap_trace_fd;
 integer sim_trap_trace_count=0;
 integer sim_handler_trace_count=0;
 reg [3:0] sim_last_trap_state=4'hf;
 reg [31:0] sim_last_pc=32'h0;
 initial begin sim_trap_trace_fd=$fopen("trap_trace.log","w"); end
 always@(posedge ui_clk)if(rst_n)begin
   if((cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg!==sim_last_trap_state) &&
      (cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code!=5'h04) &&
      sim_trap_trace_count<512)begin
     $fwrite(sim_trap_trace_fd,"TRAP_STATE cycle=%0d state=%0d pc=%h pending_pc=%h pending_code=%h pending_exc=%b buffer_valid=%b buffer_code=%h cause_int=%b cause_code=%h mie=%b mtie=%b mtip=%b mtvec_read=%h trap_read_valid=%b trap_read_addr=%h\n",
       cycle,cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg,
       cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_pc,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_code,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_pending_state_exception,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_buffer_i_valid,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_buffer_i_code,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_cause_interrupt,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_cause_code,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_status_mie,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_ie_mtie,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_ip_mtip,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_readed,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_crsPorts_read_valid,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_crsPorts_read_address);
     sim_last_trap_state=cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg;
     sim_trap_trace_count=sim_trap_trace_count+1;
   end
   if(((cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state>=32'h843123e0)&&
      (cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state<32'h84312620)) &&
      (cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state!==sim_last_pc) && sim_handler_trace_count<512)begin
     $fwrite(sim_trap_trace_fd,"TRAP_HANDLER_PC cycle=%0d pc=%h state=%0d cause_int=%b cause_code=%h mie=%b mtip=%b mtvec_read=%h\n",
       cycle,cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_stateReg,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_cause_interrupt,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_cause_code,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_status_mie,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_ip_mtip,
       cpu.u_cpu.core.TrapPlugin_logic_harts_0_trap_fsm_readed);
     sim_handler_trace_count=sim_handler_trace_count+1;
   end
   if(cpu.u_cpu.core.CsrAccessPlugin_logic_fsm_interface_read &&
      cpu.u_cpu.core.CsrAccessPlugin_logic_fsm_interface_csrId==12'h342 && sim_handler_trace_count<512)begin
     $fwrite(sim_trap_trace_fd,"CSR_MCAUSE_READ cycle=%0d pc=%h data=%h cause_int=%b cause_code=%h mie=%b\n",
       cycle,cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,
       cpu.u_cpu.core.CsrAccessPlugin_bus_read_data,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_cause_interrupt,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_cause_code,
       cpu.u_cpu.core.PrivilegedPlugin_logic_harts_0_m_status_mie);
   end
   sim_last_pc=cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state;
 end
'''
        trap_probe = trap_probe.replace(" integer sim_expected_ecall_count=0;",
                                        trap_probe_extra + " integer sim_expected_ecall_count=0;")
    if task_trace:
        # Addresses are from the diagnostic ELF recorded with this run. This
        # reads only the SIM_ONLY CPU-private backing store.
        task_probe = r'''
 integer sim_task_trace_fd;
 integer sim_task_trace_count=0;
 function automatic [31:0] sim_priv_u32(input integer base);
   sim_priv_u32={ddr.cpu_private_mem[base+3],ddr.cpu_private_mem[base+2],ddr.cpu_private_mem[base+1],ddr.cpu_private_mem[base]};
 endfunction
 initial begin sim_task_trace_fd=$fopen("task_trace.log","w"); end
 always@(posedge ui_clk)if(rst_n&&sim_task_trace_count<256&&(cycle%10000000)==0)begin
   $fwrite(sim_task_trace_fd,"TASK_TRACE cycle=%0d pc=%h tick=%h current_tcb=%h next_unblock=%h\n",
     cycle,cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,
     sim_priv_u32(32'h003211d4),sim_priv_u32(32'h00320a14),sim_priv_u32(32'h00320f84));
   sim_task_trace_count=sim_task_trace_count+1;
 end
'''
        trap_probe = trap_probe.replace(" integer sim_expected_ecall_count=0;",
                                        task_probe + " integer sim_expected_ecall_count=0;")
    if c10_internal_diag:
        # Observation-only probe for a started FreeRTOS C10 task. It samples
        # the first 1e6 NPU-clock cycles without driving any DUT signal.
        diag_probe = r'''
 integer c10_diag_fd;
 integer c10_diag_age=0;
 reg c10_diag_seen=1'b0;
 reg c10_diag_prev_fence=1'b0, c10_diag_prev_ack=1'b0;
 reg c10_diag_prev_output=1'b0, c10_diag_prev_error=1'b0;
 reg c10_diag_prev_wdone=1'b0, c10_diag_prev_cdone=1'b0;
 initial c10_diag_fd=$fopen("c10_internal_diag.log","w");
 always@(posedge clk)begin
   if(!rst_n)begin
     c10_diag_seen<=1'b0; c10_diag_age<=0;
     c10_diag_prev_fence<=1'b0; c10_diag_prev_ack<=1'b0;
     c10_diag_prev_output<=1'b0; c10_diag_prev_error<=1'b0;
     c10_diag_prev_wdone<=1'b0; c10_diag_prev_cdone<=1'b0;
   end
   else if(!c10_diag_seen && ep.started)begin
     c10_diag_seen<=1'b1; c10_diag_age<=0;
     $fwrite(c10_diag_fd,"C10_DIAG_START npu_cycle=%0d run_n=%b started=%b state=%0d job=%0d busy=%b prefix_enabled=%b sw_valid=%b sw_fence=%b sw_ack=%b sw_ack_epoch=%0d sw_ready=%b sw_active=%b sw_fence_queued=%b sw_owner=%0d sw_output=%b sw_output_epoch=%0d sw_output_error=%b sw_error=%b wdone=%b cdone=%b\n",
       ep.cycles,ep.run_n,ep.started,ep.engine.state,ep.engine.job_op,ep.engine.job.busy,
       ep.engine.prefix01.enabled,ep.engine.prefix01.sw_valid,ep.engine.prefix01.sw_fence,
       ep.engine.prefix01.sw_ack,ep.engine.prefix01.sw_ack_epoch,ep.engine.prefix01.sw_ready,
       ep.engine.sw_active,ep.engine.sw_fence_queued,ep.engine.sw_locked_owner,
       ep.engine.sw_output_valid,ep.engine.sw_output_epoch,ep.engine.sw_output_error,
       ep.engine.sw_physical_error_ui,ep.engine.prefix01.wdone[0],ep.engine.prefix01.cdone[0]);
   end else if(c10_diag_seen && c10_diag_age<1000000)begin
     c10_diag_age<=c10_diag_age+1;
     if((c10_diag_age%100000)==0||
        (ep.engine.prefix01.sw_fence&&!c10_diag_prev_fence)||
        (ep.engine.prefix01.sw_ack&&!c10_diag_prev_ack)||
        (ep.engine.sw_output_valid&&!c10_diag_prev_output)||
        (ep.engine.sw_physical_error_ui&&!c10_diag_prev_error)||
        (ep.engine.prefix01.wdone[0]&&!c10_diag_prev_wdone)||
        (ep.engine.prefix01.cdone[0]&&!c10_diag_prev_cdone)||ep.protocol_error)begin
       $fwrite(c10_diag_fd,"C10_DIAG age=%0d npu_cycle=%0d run_n=%b started=%b state=%0d job=%0d busy=%b op0=%b op1=%b protocol=%b prefix_enabled=%b camera_done=%b ingress_done=%b wdone=%b cdone=%b cv=%b cr=%b pv=%b pr=%b sw_valid=%b sw_fence=%b sw_ack=%b sw_ack_epoch=%0d sw_ready=%b sw_active=%b sw_fence_queued=%b sw_owner=%0d sw_output=%b sw_output_epoch=%0d sw_output_error=%b sw_physical_error=%b sw_control_error=%b ddr_ar=%0d ddr_aw=%0d ddr_b=%0d\n",
         c10_diag_age,ep.cycles,ep.run_n,ep.started,ep.engine.state,ep.engine.job_op,ep.engine.job.busy,
         ep.op0_visible,ep.op1_visible,ep.protocol_error,ep.engine.prefix01.enabled,
         ep.engine.prefix01.camera_done,ep.engine.prefix01.ingress_done,ep.engine.prefix01.wdone[0],
         ep.engine.prefix01.cdone[0],ep.engine.prefix01.cv,ep.engine.prefix01.cr,ep.engine.prefix01.pv,
         ep.engine.prefix01.pr,ep.engine.prefix01.sw_valid,ep.engine.prefix01.sw_fence,
         ep.engine.prefix01.sw_ack,ep.engine.prefix01.sw_ack_epoch,ep.engine.prefix01.sw_ready,
         ep.engine.sw_active,ep.engine.sw_fence_queued,ep.engine.sw_locked_owner,
         ep.engine.sw_output_valid,ep.engine.sw_output_epoch,ep.engine.sw_output_error,
         ep.engine.sw_physical_error_ui,ep.engine.sw_control_error,
         ddr.npu_ar_count,ddr.npu_aw_count,ddr.b_count);
     end
     c10_diag_prev_fence<=ep.engine.prefix01.sw_fence;
     c10_diag_prev_ack<=ep.engine.prefix01.sw_ack;
     c10_diag_prev_output<=ep.engine.sw_output_valid;
     c10_diag_prev_error<=ep.engine.sw_physical_error_ui;
     c10_diag_prev_wdone<=ep.engine.prefix01.wdone[0];
     c10_diag_prev_cdone<=ep.engine.prefix01.cdone[0];
   end
 end
'''
        trap_probe = trap_probe.replace(" integer sim_expected_ecall_count=0;",
                                        diag_probe + " integer sim_expected_ecall_count=0;")
    if trap_anchor not in tb_text:
        raise RuntimeError("tb_graph74 trap anchor changed")
    tb_text = tb_text.replace(trap_anchor, trap_probe)
    # The upstream endpoint bench watchdog only considered DDR/NPU traffic.
    # FreeRTOS startup legitimately spends longer than that in UART logging and
    # task creation before ep.run_n is asserted.  Keep the watchdog active for
    # an actually started C10 job, while avoiding a false pre-submit failure.
    stall_anchor = "if(cycle-last_activity>100000)$fatal(1,\"CPU74 stalled"
    if stall_anchor not in tb_text:
        raise RuntimeError("tb_graph74 stall watchdog anchor changed")
    # Emit one bounded snapshot at the first post-submit stall.  This keeps
    # the normal simulation fast while distinguishing a missing op0 prefix
    # publication from a DMA/DDR backpressure problem.
    stall_probe = r'''// CPU MMIO progress is real forward progress during FreeRTOS
      // startup: console_puts legitimately polls UART_STATUS while the TX
      // serializer drains a byte.  The original endpoint watchdog only
      // watched DDR/NPU counters and could abort in the middle of a valid
      // UART transfer.  Keep the watchdog active once MMIO also goes quiet.
      if ((cpu.c_d_arvalid&&cpu.c_d_arready) || (cpu.c_d_awvalid&&cpu.c_d_awready))
        last_activity=cycle;
      if(ep.run_n&&cycle-last_activity>100000)begin
      $display("C10_STALL_SNAPSHOT cycle=%0d run_n=%b started=%b op0_visible=%b op1_visible=%b protocol_error=%b state=%0d job_op=%0d loaded_rows=%0d camera_done=%b ingress_done=%b wdone0=%b sw_valid0=%b sw_fence0=%b sw_ack0=%b ddr_aw=%0d ddr_ar=%0d ddr_b=%0d",
        cycle,ep.run_n,ep.started,ep.op0_visible,ep.op1_visible,ep.protocol_error,
        ep.engine.state,ep.engine.job_op,ep.engine.job.window.load_y,
        ep.engine.prefix01.camera_done,ep.engine.prefix01.ingress_done,
        ep.engine.prefix01.wdone[0],ep.engine.sw_valid[0],ep.engine.sw_fence[0],ep.engine.sw_ack[0],
        ddr.aw_count,ddr.ar_count,ddr.b_count);
      $fatal(1,"CPU74 stalled job=%0d state=%0d loaded_rows=%0d free_before=%0d ymax=%0d tile=%0d base_y=%0d base_x=%0d",ep.engine.job_op,ep.engine.state,ep.engine.job.window.load_y,ep.engine.job.window.free_before,ep.engine.job.window.ymax,ep.engine.job.window.tile_pixel,ep.engine.job.window.base_y,ep.engine.job.window.base_x);
    end'''
    stall_text = "if(cycle-last_activity>100000)$fatal(1,\"CPU74 stalled job=%0d state=%0d loaded_rows=%0d free_before=%0d ymax=%0d tile=%0d base_y=%0d base_x=%0d\",ep.engine.job_op,ep.engine.state,ep.engine.job.window.load_y,ep.engine.job.window.free_before,ep.engine.job.window.ymax,ep.engine.job.window.tile_pixel,ep.engine.job.window.base_y,ep.engine.job.window.base_x);"
    if stall_text not in tb_text:
        raise RuntimeError("tb_graph74 detailed stall watchdog anchor changed")
    tb_text = tb_text.replace(stall_text, stall_probe, 1)
    # The FreeRTOS driver reports the first software completion after it has
    # acknowledged op0 and started the legal op1 quant mirror publication.
    # The public 0x17000000 window is therefore already reused for op1 by the
    # time the report is observed.  Capture op0 while its Fence is visible;
    # this keeps the check tied to real DDR writes without changing RTL ABI.
    quant_decl_anchor = "reg[31:0]gold_raw[0:15097599];reg[7:0]gold_quant[0:13887999],gold_act[0:24108799];"
    quant_decl = quant_decl_anchor + "\n bit op0_quant_snapshot_valid; reg[7:0]op0_quant_snapshot[0:1638399];"
    if quant_decl_anchor not in tb_text:
        raise RuntimeError("tb_graph74 quant declaration anchor changed")
    tb_text = tb_text.replace(quant_decl_anchor, quant_decl, 1)
    visible_anchor = "   if(ep.engine.prefix01.cv[0]&&ep.engine.prefix01.cr[0])check_raw(0,ep.engine.prefix01.craw[0],ep.engine.prefix01.cq[0],ep.engine.prefix01.ca[0],ep.engine.prefix01.cmask[0],ep.engine.prefix01.ctag[0]);"
    visible_probe = """   if(ep.op0_visible&&!op0_quant_snapshot_valid)begin
    for(integer i=0;i<1638400;i++)op0_quant_snapshot[i]=ddr.mem['h07000000+i];
    op0_quant_snapshot_valid=1'b1;
    $display(\"SIM_ONLY_OP0_QUANT_SNAPSHOT first=%h second=%h\",op0_quant_snapshot[0],op0_quant_snapshot[1]);
   end
""" + visible_anchor
    if visible_anchor not in tb_text:
        raise RuntimeError("tb_graph74 visible-check anchor changed")
    tb_text = tb_text.replace(visible_anchor, visible_probe, 1)
    check_anchor = "    if(kinds[op]==1&&activations[op]&&ddr.mem['h07000000+i]!==gold_quant[quant_offsets[op]+i])$fatal(1,\"CPU-visible quant op=%0d off=%0d got=%h expected=%h\",op,i,ddr.mem['h07000000+i],gold_quant[quant_offsets[op]+i]);"
    check_replacement = """    if(kinds[op]==1&&activations[op]&&
       ((op==0 ? (!op0_quant_snapshot_valid || op0_quant_snapshot[i]!==gold_quant[quant_offsets[op]+i]) :
                 (ddr.mem['h07000000+i]!==gold_quant[quant_offsets[op]+i]))))
     $fatal(1,\"CPU-visible quant op=%0d off=%0d got=%h expected=%h\",op,i,
       op==0?op0_quant_snapshot[i]:ddr.mem['h07000000+i],gold_quant[quant_offsets[op]+i]);"""
    if check_anchor not in tb_text:
        raise RuntimeError("tb_graph74 quant-check anchor changed")
    tb_text = tb_text.replace(check_anchor, check_replacement, 1)
    clear_anchor = "   if(kinds[op]==1)for(integer i=0;i<1638400;i++)ddr.mem['h07000000+i]=8'ha5;"
    clear_replacement = """   // The first FreeRTOS report closes op0 and op1 together.  Keep the
   // live public quant window intact until op1 has been checked; clearing it
   // after op0 would erase the next legal result in the same report edge.
   if(kinds[op]==1&&op!=0)for(integer i=0;i<1638400;i++)ddr.mem['h07000000+i]=8'ha5;"""
    if clear_anchor not in tb_text:
        raise RuntimeError("tb_graph74 public quant clear anchor changed")
    tb_text = tb_text.replace(clear_anchor, clear_replacement, 1)
    # The FreeRTOS service publishes one report after op1 has been fenced, so
    # the first report closes both prefix operations. Later reports carry the
    # explicit general-op index (2..73).
    report_anchor = '''    if(ep.report_o[31:24]==8'h91)begin
     if(ep.report_o[23:0]!=cpu_reports)$fatal(1,"CPU completion order expected%0d got%h",cpu_reports,ep.report_o);
     check_visible(cpu_reports);
     $display("CPU74_OP_PASS op=%0d cycles=%0d raw=%0d products=%0d DDR_aw=%0d DDR_b=%0d feed_ticks=%0d load_ticks=%0d first_feed=%0d last_feed=%0d",cpu_reports,cycle,raw_counts[cpu_reports],expected_products[cpu_reports],ddr.aw_count,ddr.b_count,feed_ticks[cpu_reports],load_ticks[cpu_reports],first_feed[cpu_reports],last_feed[cpu_reports]);
     cpu_reports++;
    end'''
    report_replacement = '''    if(ep.report_o[31:24]==8'h91)begin
     if(cpu_reports==0)begin
      check_visible(0);
      $display("CPU74_OP_PASS op=0 cycles=%0d raw=%0d products=%0d DDR_aw=%0d DDR_b=%0d feed_ticks=%0d load_ticks=%0d first_feed=%0d last_feed=%0d",cycle,raw_counts[0],expected_products[0],ddr.aw_count,ddr.b_count,feed_ticks[0],load_ticks[0],first_feed[0],last_feed[0]);
      check_visible(1);
      $display("CPU74_OP_PASS op=1 cycles=%0d raw=%0d products=%0d DDR_aw=%0d DDR_b=%0d feed_ticks=%0d load_ticks=%0d first_feed=%0d last_feed=%0d",cycle,raw_counts[1],expected_products[1],ddr.aw_count,ddr.b_count,feed_ticks[1],load_ticks[1],first_feed[1],last_feed[1]);
      cpu_reports=2;
     end else begin
      if(ep.report_o[23:0]!=cpu_reports)$fatal(1,"CPU completion order expected%0d got%h",cpu_reports,ep.report_o);
      check_visible(cpu_reports);
      $display("CPU74_OP_PASS op=%0d cycles=%0d raw=%0d products=%0d DDR_aw=%0d DDR_b=%0d feed_ticks=%0d load_ticks=%0d first_feed=%0d last_feed=%0d",cpu_reports,cycle,raw_counts[cpu_reports],expected_products[cpu_reports],ddr.aw_count,ddr.b_count,feed_ticks[cpu_reports],load_ticks[cpu_reports],first_feed[cpu_reports],last_feed[cpu_reports]);
      cpu_reports++;
     end
    end'''
    if report_anchor not in tb_text:
        raise RuntimeError("tb_graph74 report anchor changed")
    tb_text = tb_text.replace(report_anchor, report_replacement, 1)
    if fetch_trace:
        fetch_probe = '''
 integer sim_fetch_trace_count=0;
 always@(posedge ui_clk)if(rst_n)begin
  if(cpu.c_i_arvalid&&cpu.c_i_arready&&sim_fetch_trace_count<256)begin
   $display("CPU_I_AR n=%0d pc=%h addr=%h len=%0d size=%0d",sim_fetch_trace_count,cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_i_araddr,cpu.c_i_arlen,cpu.c_i_arsize);
  end
  if(cpu.c_i_rvalid&&cpu.c_i_rready&&sim_fetch_trace_count<256)begin
   $display("CPU_I_R n=%0d pc=%h data=%h resp=%0d last=%b",sim_fetch_trace_count,cpu.u_cpu.core.PcPlugin_logic_harts_0_self_state,cpu.c_i_rdata,cpu.c_i_rresp,cpu.c_i_rlast);
   sim_fetch_trace_count=sim_fetch_trace_count+1;
  end
 end
'''
        tb_copy.write_text(tb_text.replace(" integer sim_mmio_debug_count=0;", fetch_probe + " integer sim_mmio_debug_count=0;"), encoding="utf-8")
    else:
        tb_copy.write_text(tb_text, encoding="utf-8")

    fixture_text = fixture.read_text(encoding="utf-8")
    anchor = "  // Poison all producer outputs. References are separate simulation-private"
    preload = f"""  // SIM_ONLY: CPU private DDR is a separate backing store from the C10 shared window.\n  if (!$value$plusargs(\"APP_PRIVATE_MEMH=%s\", app_memh_file)) $fatal(1, \"missing APP_PRIVATE_MEMH\");\n  $readmemh(app_memh_file, cpu_private_mem);\n"""
    if anchor not in fixture_text:
        raise RuntimeError("shared_dma_fixture poison anchor changed")
    fixture_text = fixture_text.replace(
        "reg [7:0] mem[0:MEM_BYTES-1];",
        "reg [7:0] mem[0:MEM_BYTES-1];\n reg [7:0] cpu_private_mem[0:32'h00800000-1];")
    fixture_text = fixture_text.replace(
        "integer i,k;reg wactive=0,ractive=0;reg wbad=0,rbad=0;",
        "integer i,k;string app_memh_file;reg wactive=0,ractive=0;reg wbad=0,rbad=0;\n reg wcpu=0,rcpu=0;")
    fixture_text = fixture_text.replace(
        "integer waddr=0,wremaining=0,raddr=0,rremaining=0,btimer=0,rtimer=0;",
        "integer waddr=0,wremaining=0,raddr=0,rremaining=0,btimer=0,rtimer=0;")
    fixture_text = fixture_text.replace(
        "wactive<=0;ractive<=0;btimer<=0;wremaining<=0;rremaining<=0;",
        "wactive<=0;ractive<=0;wcpu<=0;rcpu<=0;btimer<=0;wremaining<=0;rremaining<=0;")
    fixture_text = fixture_text.replace(
        "wactive<=1;awready<=0;waddr<=memory_index(awaddr);wremaining<=awlen+1;",
        "wactive<=1;awready<=0;\n    if(awaddr>=30'h04000000 && awaddr<30'h04800000)begin wcpu<=1;waddr<=awaddr-30'h04000000;end\n    else begin wcpu<=0;waddr<=memory_index(awaddr);end\n    wremaining<=awlen+1;")
    fixture_text = fixture_text.replace(
        "for(k=0;k<32;k=k+1)if(wstrb[k])mem[waddr+k]<=wdata[k*8+:8];",
        "for(k=0;k<32;k=k+1)if(wstrb[k])begin\n     if(wcpu)cpu_private_mem[waddr+k]<=wdata[k*8+:8];\n     else mem[waddr+k]<=wdata[k*8+:8];\n    end")
    fixture_text = fixture_text.replace(
        "ractive<=1;arready<=0;raddr<=memory_index(araddr);rremaining<=arlen+1;rtimer<=READ_LATENCY;",
        "ractive<=1;arready<=0;\n    if(araddr>=30'h04000000 && araddr<30'h04800000)begin rcpu<=1;raddr<=araddr-30'h04000000;end\n    else begin rcpu<=0;raddr<=memory_index(araddr);end\n    rremaining<=arlen+1;rtimer<=READ_LATENCY;")
    fixture_text = fixture_text.replace(
        "for(k=0;k<32;k=k+1)rdata[k*8+:8]<=mem[raddr+k];",
        "for(k=0;k<32;k=k+1)begin\n     if(rcpu)rdata[k*8+:8]<=cpu_private_mem[raddr+k];\n     else rdata[k*8+:8]<=mem[raddr+k];\n    end")
    fixture_text = fixture_text.replace(
        "for(integer z=0;z<MEM_BYTES;z=z+1)mem[z]=0;",
        "for(integer z=0;z<MEM_BYTES;z=z+1)mem[z]=0;\n  for(integer z=0;z<32'h00800000;z=z+1)cpu_private_mem[z]=0;")
    fixture_copy.write_text(fixture_text.replace(anchor, preload + anchor), encoding="utf-8")

    vexii_text = vexii.read_text(encoding="utf-8")
    vexii_anchor = "PcPlugin_logic_harts_0_self_state <= 32'h00002000;"
    if vexii_anchor not in vexii_text:
        raise RuntimeError("Vexii reset-vector anchor changed")
    vexii_copy.write_text(vexii_text.replace(vexii_anchor,
                                              "PcPlugin_logic_harts_0_self_state <= 32'h84300000;"),
                          encoding="utf-8")
    for source, target in ((production_cpu, cpu_copy),
                           (production_peripherals, peripherals_copy),
                           (production_timer, timer_copy),
                           (production_touch_irq, touch_irq_copy),
                           (production_irq_controller, irq_controller_copy)):
        if not source.is_file():
            raise RuntimeError(f"missing production timer integration source: {source}")
        shutil.copy2(source, target)
    if fast_timer:
        cpu_text = cpu_copy.read_text(encoding="utf-8")
        timer_anchor = "d2el_time<=d2el_time+1'b1;"
        if timer_anchor not in cpu_text:
            raise RuntimeError("fast-timer d2el_time anchor changed")
        cpu_copy.write_text(cpu_text.replace(timer_anchor,
                                             "d2el_time<=d2el_time+64'd1024;", 1),
                            encoding="utf-8")

    lines = []
    for line in source_list.read_text(encoding="utf-8").splitlines():
        if line.endswith("/tb_graph74.sv"):
            lines.append(wsl_path(tb_copy))
        elif line.endswith("/shared_dma_fixture.sv"):
            lines.append(wsl_path(fixture_copy))
        elif line.endswith("/VexiiRiscv.v"):
            lines.append(wsl_path(vexii_copy))
        elif line.endswith("/cpu_ddr_storage_subsystem.v"):
            lines.append(wsl_path(cpu_copy))
        elif line.endswith("/soc_peripheral_subsystem.v"):
            lines.append(wsl_path(peripherals_copy))
        elif line.endswith("/p125_graph74_job.sv") and npu_job_source is not None:
            lines.append(wsl_path(npu_job_source.resolve()))
        elif line.endswith("/p125_stream_fifo.sv") and npu_fifo_source is not None:
            lines.append(wsl_path(npu_fifo_source.resolve()))
        elif line.endswith("/p125_upper_sppf_storage_pool.sv") and npu_upper_source is not None:
            lines.append(wsl_path(npu_upper_source.resolve()))
        else:
            lines.append(line)
    # soc_machine_timer is a new production dependency and is intentionally
    # appended once, after the source-list substitutions above.
    lines.extend(wsl_path(path) for path in
                 (timer_copy, touch_irq_copy, irq_controller_copy))
    result = run / "sources.f"
    result.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app-bin", type=Path,
                        default=Path("evidence/c10_firmware_build_20261029/source/software/freertos_demo/build/freertos_demo.app.bin"))
    parser.add_argument("--run-dir", type=Path,
                        default=Path("evidence/c10_freertos_sim_only_20261029"))
    parser.add_argument("--jobs", type=int, default=16)
    parser.add_argument("--timeout", type=int, default=180)
    parser.add_argument("--fetch-trace", action="store_true",
                        help="emit a bounded CPU I-AXI request/response trace for isolated diagnosis")
    parser.add_argument("--timer-trace", action="store_true",
                        help="trace timer MMIO/compare/IRQ and C10 endpoint handshakes")
    parser.add_argument("--trap-trace", action="store_true",
                        help="trace trap FSM, mcause, mtvec and handler PC transitions")
    parser.add_argument("--fast-timer", action="store_true",
                        help="SIM_ONLY: accelerate d2el_time by 1024x without changing timer RTL semantics")
    parser.add_argument("--task-trace", action="store_true",
                        help="trace FreeRTOS tick/TCB globals in SIM_ONLY")
    parser.add_argument("--c10-internal-diag", action="store_true",
                        help="sample C10 start, engine and shared-DMA state in SIM_ONLY")
    parser.add_argument("--npu-job-source", type=Path,
                        help="isolated replacement for p125_graph74_job.sv; never changes formal source")
    parser.add_argument("--npu-fifo-source", type=Path,
                        help="isolated replacement for p125_stream_fifo.sv; never changes formal source")
    parser.add_argument("--npu-upper-source", type=Path,
                        help="isolated upper SPPF source; never changes formal source")
    args = parser.parse_args()
    app_bin = args.app_bin.resolve()
    run = args.run_dir.resolve()
    if not app_bin.is_file():
        raise FileNotFoundError(app_bin)
    if run.exists():
        raise FileExistsError(f"refusing to overwrite existing run directory: {run}")
    run.mkdir(parents=True)
    app_memh = run / "freertos_demo.app.private.memh"
    byte_memh(app_bin, app_memh, APP_LOCAL_OFFSET - CPU_PRIVATE_LOCAL_BASE)
    sources = patched_sources(run, app_memh, fetch_trace=args.fetch_trace,
                              timer_trace=args.timer_trace, trap_trace=args.trap_trace,
                              fast_timer=args.fast_timer, task_trace=args.task_trace,
                              c10_internal_diag=args.c10_internal_diag,
                              npu_job_source=args.npu_job_source,
                              npu_fifo_source=args.npu_fifo_source,
                              npu_upper_source=args.npu_upper_source)
    shutil.copy2(GOLDEN / "sim/work/c10_full74_20261028/firmware.memh", run / "boot.memh")
    shutil.copy2(GOLDEN / "bench/silu.mem", run / "silu.mem")
    (run / "rtl/post").mkdir(parents=True)
    for name in ("cy_exp.mem", "cy_sigmoid.mem"):
        shutil.copy2(GOLDEN / "rtl/p125_npu_c10_20261028/post" / name, run / "rtl/post" / name)

    include_dirs = [
        GOLDEN / "sim/deps/parent_selected/dataflow/P02_UPSTREAM/snapshot/source/cpu/core",
        GOLDEN / "sim/deps/parent_selected/dataflow/P02_UPSTREAM/snapshot/source/soc",
    ]
    prefix = ["wsl.exe", "-d", "Ubuntu-A", "--cd", wsl_path(run), "--"]
    flags = ["--timing", "--assert", "-DPRINTF_COND=0", "-Wno-fatal", "--threads", "1",
             "-Uverilator", "-GDDR_STRESS=0", "--top-module", "tb_graph74", "--binary"]
    for include in include_dirs:
        flags.append("+incdir+" + wsl_path(include))
    obj = run / "obj"
    compile_cmd = prefix + ["verilator", *flags, "-j", str(args.jobs), "--output-split", "12000",
                            "--output-split-cfuncs", "200", "-MAKEFLAGS", "OPT_GLOBAL=-O2",
                            "--Mdir", wsl_path(obj), "-o", "sim", "-f", wsl_path(sources)]
    compile_log = run / "compile.log"
    started = time.monotonic()
    with compile_log.open("w", encoding="utf-8") as stream:
        compile_code = subprocess.run(compile_cmd, stdout=stream, stderr=subprocess.STDOUT).returncode
    compile_seconds = round(time.monotonic() - started, 2)

    run_code = None
    run_seconds = None
    sim_output = ""
    if compile_code == 0:
        sim_cmd = prefix + [wsl_path(obj / "sim"), f"+BOOT={wsl_path(run / 'boot.memh')}",
                            f"+APP_PRIVATE_MEMH={wsl_path(app_memh)}",
                            f"+DATA={wsl_path(GOLDEN / 'sim/deps/ingress')}",
                            f"+MODEL={wsl_path(GOLDEN / 'sim/deps/workload/connected_model.hex')}",
                            f"+RAW={wsl_path(GOLDEN / 'sim/deps/workload/full_raw_int32.bin')}",
                            f"+QUANT={wsl_path(GOLDEN / 'sim/deps/workload/full_quant_reference.bin')}",
                            f"+REFERENCE={wsl_path(GOLDEN / 'sim/deps/workload/connected_reference.bin')}"]
        run_log = run / "run.log"
        started = time.monotonic()
        try:
            completed = subprocess.run(sim_cmd, cwd=run, stdout=run_log.open("w", encoding="utf-8"),
                                       stderr=subprocess.STDOUT, timeout=args.timeout)
            run_code = completed.returncode
        except subprocess.TimeoutExpired:
            run_code = 124
        run_seconds = round(time.monotonic() - started, 2)
        if run_log.exists():
            sim_output = run_log.read_text(encoding="utf-8", errors="replace")

    marker = next((line for line in sim_output.splitlines() if line.startswith("PASS P125_CPU74")), None)
    app_marker = next((line for line in sim_output.splitlines()
                       if "SOC_NPU_C10_GRAPH74_" in line or "SOC_NPU_C10_" in line), None)
    result = {
        "updated_at": datetime.now().astimezone().isoformat(),
        "status": "PASS" if compile_code == 0 and run_code == 0 and marker else "PENDING_OR_FAIL",
        "qualification": "SIM_ONLY_FREERTOS_APP_PRELOAD_NO_BOARD_TRANSPORT",
        "compile_exit_code": compile_code, "run_exit_code": run_code,
        "compile_seconds": compile_seconds, "run_seconds": run_seconds,
        "app_bin": str(app_bin), "app_bin_sha256": sha256(app_bin),
        "app_private_memh_sha256": sha256(app_memh), "app_address": hex(APP_ADDRESS),
        "cpu_private_local_window": [hex(CPU_PRIVATE_LOCAL_BASE), hex(CPU_PRIVATE_LOCAL_LIMIT)],
        "app_local_offset": hex(APP_LOCAL_OFFSET),
        "full74_marker": marker, "firmware_marker": app_marker,
        "scope": "Fresh CPU instruction execution with new FreeRTOS ELF preloaded into shared AXI DDR model; formal UART loader bypassed only for SIM_ONLY.",
        "payload_manifest": "evidence/c10_ddr_payload_manifest_20261029/SIM_ONLY_PRELOAD_MANIFEST.json",
        "compile_log": "compile.log", "run_log": "run.log", "sources": "sources.f",
        "rtl_overrides": {
            "p125_graph74_job.sv": str(args.npu_job_source.resolve()) if args.npu_job_source else None,
            "p125_stream_fifo.sv": str(args.npu_fifo_source.resolve()) if args.npu_fifo_source else None,
            "p125_upper_sppf_storage_pool.sv": str(args.npu_upper_source.resolve()) if args.npu_upper_source else None,
        },
        "rtl_override_sha256": {
            name: sha256(path.resolve()) for name, path in (
                ("p125_graph74_job.sv", args.npu_job_source),
                ("p125_stream_fifo.sv", args.npu_fifo_source),
                ("p125_upper_sppf_storage_pool.sv", args.npu_upper_source),
            ) if path is not None
        },
        "pnr_sta": "PENDING", "bitstream": "NOT_STARTED", "board": "NOT_STARTED",
        "next_failure_hint": "Inspect firmware_marker and run.log; a timeout/failure does not qualify dynamic C10 Golden.",
    }
    (run / "RESULT.json").write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2, ensure_ascii=False))
    return 0 if result["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
