#include "systemc.h"

#include "riscv_main.h"
#include "testbench_vbase.h"
#include "tb_axi4_mem.h"
#include "cache_profile.h"

#include "cosim_api.h"

#include "riscv_top.h"
#include "Vriscv_top.h"
#include "Vriscv_top__Syms.h"

#include "riscv.h"
#include "elf_load.h"

#include <unistd.h>
#include <stdint.h>

//-----------------------------------------------------------------
// Module
//-----------------------------------------------------------------
class testbench: public testbench_vbase, public cosim_cpu_api, public cosim_mem_api
{
public:

    //-----------------------------------------------------------------
    // Instances / Members
    //-----------------------------------------------------------------      
    riscv_top                   *m_dut;
    tb_axi4_mem                 *m_icache_mem;
    tb_axi4_mem                 *m_dcache_mem;

    sc_signal <axi4_slave>      mem_i_in;
    sc_signal <axi4_master>     mem_i_out;

    sc_signal <axi4_slave>      mem_d_in;
    sc_signal <axi4_master>     mem_d_out;

    sc_signal < bool >          intr_in;

    sc_signal < sc_uint <32> >  reset_vector_in;

    int                         m_argc;
    char**                      m_argv;

    //-----------------------------------------------------------------
    // process
    //-----------------------------------------------------------------
    void process(void) 
    {
        int exitcode;

        cosim::instance()->attach_cpu("rtl", this);
        cosim::instance()->attach_mem("rtl", this, 0, 0xFFFFFFFF);

        wait();

        exit(riscv_main(cosim::instance(), m_argc, m_argv));
    }

    //-----------------------------------------------------------------
    // Trace
    //-----------------------------------------------------------------
    void add_trace(sc_trace_file * fp, std::string prefix)
    {
        // Add signals to trace file
        #define TRACE_SIGNAL(a) sc_trace(fp,a,#a);
        TRACE_SIGNAL(clk);
        TRACE_SIGNAL(rst);

        m_dut->add_trace(fp, "");
    }

    void abort(void) override
    {
        if (!m_metrics_printed)
        {
            cout << "CACHE_METRICS cycles=" << m_cycles
                 << " icache_read_bursts=" << m_icache_mem->read_bursts()
                 << " icache_line_refills=" << m_icache_mem->line_refill_bursts()
                 << " icache_read_beats=" << m_icache_mem->read_beats()
                 << " dcache_read_bursts=" << m_dcache_mem->read_bursts()
                 << " dcache_line_refills=" << m_dcache_mem->line_refill_bursts()
                 << " dcache_read_beats=" << m_dcache_mem->read_beats()
                 << " dcache_write_bursts=" << m_dcache_mem->write_bursts()
                 << " dcache_line_writebacks=" << m_dcache_mem->line_writeback_bursts()
                 << " dcache_write_beats=" << m_dcache_mem->write_beats()
                 << endl;
            m_metrics_printed = true;
            m_i_profile.print("CACHE_PROFILE", "I", m_cycles);
            m_d_profile.print("CACHE_PROFILE", "D", m_cycles);
            if (m_workload_start_seen && !m_workload_end_seen)
                cout << "CACHE_WORKLOAD_PROFILE_MISSING end=0" << endl;
        }
        testbench_vbase::abort();
    }


    void set_testcase(int tc) { }
    void set_delays(bool en) { }
    void set_iterations(int iterations) { }
    void set_argcv(int argc, char* argv[]) { m_argc = argc; m_argv = argv; }

    SC_HAS_PROCESS(testbench);
    testbench(sc_module_name name): testbench_vbase(name)
    {
        m_dut = new riscv_top("DUT");
        m_dut->clk_in(clk);
        m_dut->rst_in(rst);
        m_dut->axi_i_out(mem_i_out);
        m_dut->axi_i_in(mem_i_in);
        m_dut->axi_d_out(mem_d_out);
        m_dut->axi_d_in(mem_d_in);
        m_dut->intr_in(intr_in);
        m_dut->reset_vector_in(reset_vector_in);

        // Instruction Cache Memory
        m_icache_mem = new tb_axi4_mem("ICACHE_MEM");
        m_icache_mem->clk_in(clk);
        m_icache_mem->rst_in(rst);
        m_icache_mem->axi_in(mem_i_out);
        m_icache_mem->axi_out(mem_i_in);

        // Data Cache Memory
        m_dcache_mem = new tb_axi4_mem("DCACHE_MEM");
        m_dcache_mem->clk_in(clk);
        m_dcache_mem->rst_in(rst);
        m_dcache_mem->axi_in(mem_d_out);
        m_dcache_mem->axi_out(mem_d_in);

        m_metrics_printed = false;
        m_cycles = 0;
        // Optional backing RAM for ELF files that do not reserve their stack.
        const char *ram_bytes = getenv("CACHE_RAM_BYTES");
        if (ram_bytes)
        {
            const uint32_t size = strtoul(ram_bytes, NULL, 0);
            sc_assert(size && size <= 16 * 1024 * 1024 && (size % 32) == 0);
            sc_assert(create_memory(0, size));
        }

        verilator_trace_enable("verilator.vcd", m_dut);
    }

    //-----------------------------------------------------------------
    // create_memory: Create memory region
    //-----------------------------------------------------------------
    bool create_memory(uint32_t base, uint32_t size, uint8_t *mem = NULL)
    {
        if (!size) return true;
        const uint64_t end = (uint64_t(base) + size + 31) & ~uint64_t(31);
        base &= ~uint32_t(31);
        if (end > 0x100000000ULL) return false;
        // Allocate only uncovered spans. Fully covered ELF sections need no
        // new region and must not zero bytes loaded by a preceding section.
        for (uint64_t addr = base; addr < end; )
        {
            if (m_icache_mem->valid_addr(uint32_t(addr))) { ++addr; continue; }
            const uint32_t start = uint32_t(addr);
            while (addr < end && !m_icache_mem->valid_addr(uint32_t(addr))) ++addr;
            const uint32_t length = uint32_t(addr - start);
            if (!m_icache_mem->add_region(start, length)) return false;
            uint8_t *data = m_icache_mem->get_array(start);
            if (!m_dcache_mem->add_region(data, start, length)) return false;
            memset(data, 0, length);
        }
        return true;
    }

    bool valid_addr(uint32_t addr) { return true; } 
    //-----------------------------------------------------------------
    // write: Write byte into memory
    //-----------------------------------------------------------------
    void write(uint32_t addr, uint8_t data)
    {
        m_dcache_mem->write(addr, data);
    }
    //-----------------------------------------------------------------
    // write: Read byte from memory
    //-----------------------------------------------------------------
    uint8_t read(uint32_t addr)
    {
        return m_dcache_mem->read(addr);
    }

    // Status    
    bool get_fault(void) { return false; }
    bool get_stopped(void) { return false; } 

    void step(void)
    {
        wait();
        auto csr = m_dut->m_rtl->v->u_core->u_csr->u_csrfile;
        const bool start = csr->get_profile_marker_start();
        const bool end = csr->get_profile_marker_end();
        if (start)
        {
            m_i_workload = cache_profile();
            m_d_workload = cache_profile();
            m_workload_cycles = 0;
            m_workload_start_seen = true;
            m_workload_end_seen = false;
            m_workload_active = true;
        }
        if (end && m_workload_active)
        {
            m_workload_active = false;
            m_workload_end_seen = true;
            m_i_workload.print("CACHE_WORKLOAD_PROFILE", "I", m_workload_cycles);
            m_d_workload.print("CACHE_WORKLOAD_PROFILE", "D", m_workload_cycles);
        }
        const unsigned i_events = m_dut->m_rtl->v->u_icache->profile_cache_events();
        const unsigned d_events = m_dut->m_rtl->v->u_dcache->u_core->profile_cache_events();
        m_i_profile.sample(i_events, mem_i_out.read(), mem_i_in.read());
        m_d_profile.sample(d_events, mem_d_out.read(), mem_d_in.read());
        if (m_workload_active && !start && !end)
        {
            ++m_workload_cycles;
            m_i_workload.sample(i_events, mem_i_out.read(), mem_i_in.read());
            m_d_workload.sample(d_events, mem_d_out.read(), mem_d_in.read());
        }
        m_cycles++;
    }

    // Reset core to execute from specified PC
    void reset(uint32_t addr)
    {
        reset_vector_in.write(addr);
    }

    // Trigger interrupt
    void set_interrupt(int irq)   { }

    void enable_trace(uint32_t mask) { }

    // State after execution
    uint32_t  get_opcode(void)    { }
    uint32_t  get_pc(void)
    {
        static uint32_t last_pc = 0;

        if (m_dut->m_rtl->v->u_core->u_issue->complete_valid0())
            last_pc = m_dut->m_rtl->v->u_core->u_issue->complete_pc0();


        return last_pc;
    }    
    bool      get_reg_valid(int r){ return 0; }//m_dut->u_core.u_decode.get_reg_valid(r); }
    uint32_t  get_register(int r) { return 0; }//m_dut->u_core.u_decode.get_register(r); }
    int       get_num_reg(void)   { return 32; }

    void      set_register(int r, uint32_t val)
    {
        //m_dut->u_core.u_decode.set_register(r, val);
    }

    bool      m_metrics_printed;
    uint64_t  m_cycles;
    cache_profile m_i_profile, m_d_profile, m_i_workload, m_d_workload;
    bool m_workload_active = false, m_workload_start_seen = false, m_workload_end_seen = false;
    uint64_t m_workload_cycles = 0;
};
