#include "Vtb_graph74.h"
#include "Vtb_graph74_tb_graph74.h"
#include "verilated.h"
#include <cstdio>

// Read-only observer linked against the retained failed model, no RTL rebuild.
int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    Vtb_graph74 top{&context};
    bool last_clock = false;
    unsigned old_read = 0, old_fill = 0;
    while (!context.gotFinish()) {
        top.eval();
        auto* r = top.tb_graph74;
#define P(name) r->__PVT__ep__DOT__engine__DOT__prefix01__DOT__##name
#define M(name) r->__PVT__bank_pair_monitor__DOT__##name
        bool clock = r->__PVT__clk;
        if (last_clock && !clock) {
            unsigned read = P(pixels1__DOT__read_tile);
            unsigned fill = P(pixels1__DOT__fill_tile);
            bool put = P(pixels1__DOT__put);
            unsigned tag = (P(ctag) >> 24) & 0xffffff;
            if (read >= 39 && read <= 44 &&
                (read != old_read || fill != old_fill || (put && !(tag & 31)))) {
                std::printf("K_REPLAY_TIMELINE t=%llu fill=%u read=%u ready=%u put=%u tag=%u overlap=%llu\n",
                    static_cast<unsigned long long>(context.time()), fill, read,
                    P(pixels1__DOT__ready_bank), put, tag,
                    static_cast<unsigned long long>(M(overlap)[1]));
            }
            old_read = read;
            old_fill = fill;
            if (read >= 45) {
                std::printf("K_REPLAY_COVERAGE_OBSERVATION_ONLY low=%llu high=%llu reads=%llu holds=%llu checks=%llu overlap=%llu\n",
                    static_cast<unsigned long long>(M(low_writes)[1]),
                    static_cast<unsigned long long>(M(high_writes)[1]),
                    static_cast<unsigned long long>(M(reads)[1]),
                    static_cast<unsigned long long>(M(holds)[1]),
                    static_cast<unsigned long long>(M(checks)[1]),
                    static_cast<unsigned long long>(M(overlap)[1]));
                return 0;
            }
        }
        last_clock = clock;
        if (!top.eventsPending()) return 2;
        context.time(top.nextTimeSlot());
    }
    return 3;
}
