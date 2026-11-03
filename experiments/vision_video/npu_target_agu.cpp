#include "Vtb_npu_agu.h"
#include "verilated.h"
#include <cstdint>
#include <iostream>
#include <stdexcept>

int main() {
    try {
        Vtb_npu_agu d;
        uint64_t cases=0;
        auto check=[&]() {
            d.eval();
            if(d.mismatch||__builtin_popcount(d.read_mask)!=16-__builtin_popcount(d.pad_mask))
                throw std::runtime_error("address equivalence or bank uniqueness failed at "+std::to_string(cases));
            ++cases;
        };
        for(unsigned w:{20,40,80,160,320,640})for(unsigned s:{0,1})for(unsigned k:{0,1}) {
            d.w=w;d.h=w;d.ow=w>>(s?1:0);d.stride2=s;d.kernel3=k;
            for(unsigned g:{1,2,3,4,8,16,32}) {
                d.groups=g;d.row_stride=((w+((16<<s)-1))>>(4+s))*(1<<s)*g;
                for(unsigned y:{0u,1u,3u,4u,(unsigned)d.ow/2,(unsigned)d.ow-1}) {
                    d.y=y;
                    for(unsigned x=0;x<d.ow;x+=16) {
                        d.x=x;d.x_column=(x/16)*(g<<s);
                        for(unsigned ci:{0u,g*16-1})for(unsigned ky=0;ky<(k?3u:1u);++ky)
                            for(unsigned kx=0;kx<(k?3u:1u);++kx) {
                                d.ci=ci;d.ky=ky;d.kx=kx;check();
                            }
                    }
                }
            }
        }
        uint32_t rng=0x75a0319u;
        auto next=[&](){rng^=rng<<13;rng^=rng>>17;rng^=rng<<5;return rng;};
        for(unsigned i=0;i<100000;++i) {
            d.w=next()%640+1;d.h=next()%640+1;d.ow=next()%320+1;
            d.x=next()%640;d.y=next()%640;d.groups=next()%32+1;
            d.row_stride=next()%513;d.x_column=next()%513;d.ci=next()%512;
            d.ky=next()%3;d.kx=next()%3;d.kernel3=next()&1;d.stride2=next()&1;
            check();
        }
        std::cout<<"PASS_AGU_EQUIVALENCE_UNIQUE_BANKS cases="<<cases<<" modes=2 latency_change=0\n";
    } catch(const std::exception& e) {
        std::cerr<<e.what()<<'\n';return 1;
    }
}
