#include "Vtb_graph74.h"
#include "Vtb_graph74_tb_graph74.h"
#include "verilated.h"
#include <cstdio>

// Read-only observation of the failed compiled RTL, never drives a DUT port.
int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    Vtb_graph74 top{&context};
    bool last_clock = false;
    unsigned old_fill = 0, old_read = 0, old_ready = 0;
    while (!context.gotFinish()) {
        top.eval();
        auto* r = top.tb_graph74;
#define P(name) r->__PVT__ep__DOT__engine__DOT__prefix01__DOT__##name
        const bool clock = r->__PVT__clk;
        if (last_clock && !clock) {
            const unsigned fill = P(pixels1__DOT__fill_tile);
            const unsigned read = P(pixels1__DOT__read_tile);
            const unsigned ready = P(pixels1__DOT__ready_bank);
            const unsigned tag = (P(ctag) >> 24) & 0xffffff;
            const bool put = P(pixels1__DOT__put);
            const bool issue = r->ep__DOT__engine__DOT__prefix01__DOT____Vcellout__pixels1__retire_re;
            if ((fill >= 37 && fill <= 45) &&
                (fill != old_fill || read != old_read || ready != old_ready ||
                 (put && ((tag & 31) == 0 || (tag & 31) == 31)) ||
                 (issue && (P(pixels1__DOT__pixel_index) == 0 || P(pixels1__DOT__pixel_index) == 31)))) {
                std::printf("LOCAL_TIMELINE t=%llu fill=%u read=%u ready=%u put=%u issue=%u tag=%u "
                            "pixel=%u group=%u cv=%u cr=%u pv=%u pr=%u pause=%u mirror_fill=%u mirror_read=%u overlap=%llu\n",
                    static_cast<unsigned long long>(context.time()), fill, read, ready, put, issue, tag,
                    P(pixels1__DOT__pixel_index), P(pixels1__DOT__group_index), P(cv), P(cr), P(pv), P(pr),
                    P(diagnostic_pause), P(output1__DOT__fill_stripe), P(output1__DOT__read_stripe),
                    static_cast<unsigned long long>(r->__PVT__bank_pair_monitor__DOT__overlap[1]));
            }
            old_fill = fill; old_read = read; old_ready = ready;
            if (read >= 45) {
                std::puts("LOCAL_TIMELINE_COMPLETE_OBSERVATION_NOT_PASS");
                return 0;
            }
        }
        last_clock = clock;
        if (!top.eventsPending()) return 2;
        context.time(top.nextTimeSlot());
    }
    return 3;
}
