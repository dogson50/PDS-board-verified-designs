#include "Vtb_graph74.h"
#include "Vtb_graph74_tb_graph74.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>

static bool overlaps(uint32_t address, uint32_t beats, uint32_t first, uint32_t end) {
    return uint64_t(address) < end && uint64_t(address) + uint64_t(beats) * 32 > first;
}

// Observe the model's latched accepted transaction, never drive DUT signals.
int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    Vtb_graph74 top{&context};
    uint32_t reads = 0, writes = 0;
    uint64_t weight_read_bytes = 0, camera_read_bytes = 0;
    while (!context.gotFinish()) {
        top.eval();
        auto* r = top.tb_graph74;
#define D(name) r->__PVT__ddr__DOT__##name
        if (D(ar_count) != reads) {
            if (D(ar_count) != reads + 1 || !D(rremaining)) return 2;
            reads = D(ar_count);
            if (!D(rcpu)) {
                if (overlaps(D(raddr), D(rremaining), 0x02aa3000, 0x04000000)) {
                    std::fprintf(stderr, "RESIDENCY_FAIL scratch AR=%08x beats=%u\n", D(raddr), D(rremaining));
                    return 3;
                }
                if (overlaps(D(raddr), D(rremaining), 0x04000000, 0x06d06800))
                    weight_read_bytes += uint64_t(D(rremaining)) * 32;
                if (overlaps(D(raddr), D(rremaining), 0x02800000, 0x02aa3000))
                    camera_read_bytes += uint64_t(D(rremaining)) * 32;
            }
        }
        if (D(aw_count) != writes) {
            if (D(aw_count) != writes + 1 || !D(wremaining)) return 4;
            writes = D(aw_count);
            if (!D(wcpu) && overlaps(D(waddr), D(wremaining), 0x02aa3000, 0x06d06800)) {
                std::fprintf(stderr, "RESIDENCY_FAIL scratch/weights AW=%08x beats=%u\n", D(waddr), D(wremaining));
                return 5;
            }
        }
        if (context.gotFinish()) break;
        if (!top.eventsPending()) return 6;
        context.time(top.nextTimeSlot());
    }
    top.final();
    if (!reads || !writes || !weight_read_bytes || !camera_read_bytes) return 7;
    FILE* fd = std::fopen("residency_metrics.json", "w");
    if (!fd) return 8;
    std::fprintf(fd, "{\"axi_aw\":%u,\"axi_ar\":%u,\"weight_read_burst_bytes\":%llu,\"camera_read_burst_bytes\":%llu,"
                     "\"scratch_reads\":0,\"scratch_writes\":0,\"weight_writes\":0}\n",
                 writes, reads, static_cast<unsigned long long>(weight_read_bytes),
                 static_cast<unsigned long long>(camera_read_bytes));
    std::fclose(fd);
    std::puts("C10_FULL74_RESIDENCY_OBSERVER_COMPLETE_REQUIRES_ORIGINAL_GOLDEN_PASS");
    return 0;
}
