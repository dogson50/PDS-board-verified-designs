#include "Vtb_graph74.h"
#include "Vtb_graph74_tb_graph74.h"
#include "verilated.h"
#include <cstdio>

int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    Vtb_graph74 top{&context};
    while (!context.gotFinish() && context.time() < 762390000) {
        top.eval();
        auto* r=top.tb_graph74;
        if (context.time() >= 762380000) {
            std::printf("FIRST_OBSERVE t=%llu clk=%u q=%08x a=%08x eq=%02x ea=%02x seen=%u cv=%u cr=%u\n",
                static_cast<unsigned long long>(context.time()), r->__PVT__clk,
                r->__PVT__ep__DOT__engine__DOT__prefix01__DOT__cq[0],
                r->__PVT__ep__DOT__engine__DOT__prefix01__DOT__ca[0],
                r->__PVT__quant[0],r->__PVT__act[0],r->__PVT__seen[0],
                r->__PVT__ep__DOT__engine__DOT__prefix01__DOT__cv,
                r->__PVT__ep__DOT__engine__DOT__prefix01__DOT__cr);
        }
        if (!top.eventsPending()) return 2;
        context.time(top.nextTimeSlot());
    }
    std::puts("PREFIX_FIRST_OBSERVATION_NOT_PASS");
    return 0;
}
