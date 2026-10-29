#include "Vtb_graph74.h"
#include "Vtb_graph74_tb_graph74.h"
#include "verilated.h"
#include <cstdio>

// Read-only observation of the retained failed model. No signal assignments.
int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    Vtb_graph74 top{&context};
    unsigned next = 10000;
    while (!context.gotFinish()) {
        top.eval();
        auto* r = top.tb_graph74;
#define P(name) r->__PVT__ep__DOT__engine__DOT__prefix01__DOT__##name
#define D(name) r->__PVT__ddr__DOT__##name
        const unsigned ticks = r->__PVT__coverage_hold_ticks;
        if (ticks >= next) {
            std::printf("DEPENDENCY ticks=%u t=%llu iv=%u ir=%u camera=%u/%u wv=%u wr=%u pv=%u pr=%u "
                        "window0_y=%u free=%u window1_y=%u tile_y=%u ready_rows=%u "
                        "retire_fill=%u output0_ready=%u output1_ready=%u "
                        "rgb0_ready=%u rgb0_load=%u rgb0_exec=%u rgb1_ready=%u rgb1_load=%u rgb1_exec=%u "
                        "writer_state=%u writer_ready=%u ddr_active=%u ddr_cpu=%u ddr_addr=%08x ddr_ready=%u\n",
                ticks, static_cast<unsigned long long>(context.time()), P(iv), P(ir), P(camera_valid), P(camera_ready),
                P(wv), P(wr), P(pv), P(pr), P(window0__DOT__load_y), P(window0__DOT__free_before),
                P(window1__DOT__load_y), P(window1__DOT__tile_y), P(window1__DOT__ready_rows),
                P(pixels1__DOT__fill_tile), P(output0__DOT__ready_bank), P(output1__DOT__ready_bank),
                P(preprocess_mirror__BRA__0__KET____DOT__packer__DOT__ready_bank),
                P(preprocess_mirror__BRA__0__KET____DOT__packer__DOT__load_stripe),
                P(preprocess_mirror__BRA__0__KET____DOT__packer__DOT__exec_stripe),
                P(preprocess_mirror__BRA__1__KET____DOT__packer__DOT__ready_bank),
                P(preprocess_mirror__BRA__1__KET____DOT__packer__DOT__load_stripe),
                P(preprocess_mirror__BRA__1__KET____DOT__packer__DOT__exec_stripe),
                r->__PVT__ep__DOT__engine__DOT__chain_writer__DOT__state,
                r->__PVT__ep__DOT__engine__DOT__chain_writer__DOT__ready_bank,
                D(wactive), D(wcpu), D(waddr), D(wready));
            std::fflush(stdout);
            if (next == 49980) {
                std::puts("DEPENDENCY_OBSERVATION_COMPLETE_NOT_TEST_PASS");
                return 0;
            }
            next = next == 40000 ? 49980 : next + 10000;
        }
        if (!top.eventsPending()) return 2;
        context.time(top.nextTimeSlot());
    }
    return 3;
}
