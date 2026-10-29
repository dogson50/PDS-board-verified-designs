#include "Vtb_c10_retirement_mirror.h"
#include "Vtb_c10_retirement_mirror___024root.h"
#include "verilated.h"
#include <cstdio>

// Read-only harness for the existing failed model; no new RTL compilation.
int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    Vtb_c10_retirement_mirror top{&context};
    while (!context.gotFinish() && context.time() < 3662000) {
        top.eval();
        auto* r = top.rootp;
#define R(name) r->tb_c10_retirement_mirror__DOT__##name
        if (R(clk) && R(s_valid) && R(s_ready) && R(s_tag) < 2) {
            std::printf("INPUT t=%llu tag=%u q0=%08x%08x q3=%08x%08x a0=%08x%08x lwe=%u hwe=%u accepted=%u\n",
                static_cast<unsigned long long>(context.time()), R(s_tag),
                R(s_quant)[1], R(s_quant)[0], R(s_quant)[7], R(s_quant)[6],
                R(s_activated)[1], R(s_activated)[0], R(lwe), R(hwe), R(accepted));
            std::printf("WRITE wd0=%08x%08x bank_bundle8=%08x bank_bundle9=%08x\n",
                R(wd)[1], R(wd)[0], R(storage__DOT__wd)[8], R(storage__DOT__wd)[9]);
        }
        if (context.time() >= 3600000) {
            std::printf("OBS t=%llu clk=%u mv=%u mr=%u received=%u tag=%016llx q=%08x%08x%08x%08x a=%08x%08x%08x%08x lo0=%08x%08x hi0=%08x%08x sel=%u re=%u\n",
                static_cast<unsigned long long>(context.time()), R(clk), R(m_valid), R(m_ready), R(received),
                static_cast<unsigned long long>(R(m_tag)),
                R(m_quant)[3], R(m_quant)[2], R(m_quant)[1], R(m_quant)[0],
                R(m_activated)[3], R(m_activated)[2], R(m_activated)[1], R(m_activated)[0],
                R(pixels__DOT__lo_q)[0][1], R(pixels__DOT__lo_q)[0][0],
                R(pixels__DOT__hi_q)[0][1], R(pixels__DOT__hi_q)[0][0], R(pixels__DOT__select_q), R(re));
            std::printf("BANK pre=%u re=%u lwe=%u hwe=%u rd8=%08x rd9=%08x lrd8=%08x lrd9=%08x expected=%08x%08x\n",
                R(pre), R(storage__DOT__re), R(storage__DOT__lwe), R(storage__DOT__hwe),
                R(storage__DOT__bank_rd)[8], R(storage__DOT__bank_rd)[9],
                R(storage__DOT__lrd)[8], R(storage__DOT__lrd)[9],
                R(monitor__DOT__expected_lo)[1][1], R(monitor__DOT__expected_lo)[1][0]);
        }
        if (!top.eventsPending()) return 2;
        context.time(top.nextTimeSlot());
    }
    std::puts("OBSERVATION_ONLY_STOP_BEFORE_KNOWN_FATAL_NOT_PASS");
    return 0;
}
