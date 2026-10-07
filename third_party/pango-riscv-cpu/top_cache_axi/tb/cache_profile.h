#ifndef CACHE_PROFILE_H
#define CACHE_PROFILE_H

#include <stdint.h>
#include <iostream>
#include "axi4.h"

struct cache_profile
{
    uint64_t events[7] = {};
    uint64_t read_bursts = 0, read_beats = 0;
    uint64_t write_bursts = 0, write_beats = 0;

    void sample(unsigned mask, const axi4_master &m, const axi4_slave &s)
    {
        for (unsigned i = 0; i < 7; ++i)
            events[i] += (mask >> i) & 1;
        read_bursts += m.ARVALID && s.ARREADY;
        read_beats += s.RVALID && m.RREADY;
        write_bursts += m.AWVALID && s.AWREADY;
        write_beats += m.WVALID && s.WREADY;
    }

    void print(const char *scope, const char *cache, uint64_t cycles) const
    {
        const char *names[] = {"access", "hit", "miss", "refill", "writeback",
                               "request_blocked", "miss_service"};
        std::cout << scope << " cache=" << cache << " cycles=" << cycles;
        for (unsigned i = 0; i < 7; ++i)
            std::cout << " " << names[i] << "=" << events[i];
        std::cout << " read_bursts=" << read_bursts << " read_beats=" << read_beats
                  << " write_bursts=" << write_bursts << " write_beats=" << write_beats
                  << std::endl;
    }
};
#endif
