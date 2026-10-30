#include "Vc10_compute_compare.h"
#include "verilated.h"
#include <array>
#include <cstdint>
#include <cstdio>
#include <stdexcept>
#include <string>

static void require(bool ok, const std::string& why) {
    if (!ok) throw std::runtime_error(why);
}
struct Packet {
    std::array<uint32_t,32> data{};
    uint32_t mask,tag,index,mode;
    bool operator==(const Packet&) const = default;
};
class Suite {
    Vc10_compute_compare top;
    uint64_t cycles=0;
    std::array<bool,2> held{};
    std::array<Packet,2> previous{};
    std::array<unsigned,2> feeds{},commands{},outputs{},stalls{};
    std::array<std::array<Packet,32>,2> packets{};
    unsigned comparisons=0;
    Packet packet(int d) {
        Packet p;
        const auto& data=d?top.data1:top.data0;
        for (int i=0;i<32;i++) p.data[i]=data[i];
        p.mask=d?top.mask1:top.mask0;p.tag=d?top.tag1:top.tag0;
        p.index=d?top.index1:top.index0;p.mode=d?top.mode1:top.mode0;
        return p;
    }
    void edge() {
        top.clock=1;top.eval();top.clock=0;top.eval();cycles++;
    }
    static int value(bool a,int id,int k,int beat,int lane) {
        return k==2304?(a?-128:(lane%2?127:-128)):
            int(int8_t(((a?beat*19+lane*37+id*11:beat*7+lane*23+id*41)^(a?0x9d:0xd3))&255));
    }
    template<class T> static void operand(T& out,bool a,int id,int k,int beat) {
        for(int i=0;i<16;i++)out[i]=0;
        for(int lane=0;lane<64;lane++)
            out[lane/4]|=uint32_t(uint8_t(value(a,id,k,beat,lane)))<<((lane%4)*8);
    }
    static int bm(int mode,int tile) {return mode==0?tile*16:mode==1?(tile/2)*16:0;}
    static int bn(int mode,int tile) {return mode==0?0:mode==1?(tile%2)*16:tile*16;}
    void check_numeric(const Packet& p,int id,int mode,int k,int m,int n) {
        uint32_t mask=0;
        require(p.tag==unsigned(id)&&p.mode==unsigned(mode),"result metadata");
        for(int lane=0;lane<32;lane++) {
            int flat=int(p.index)*8+lane%8,tile=lane/8;
            int row=bm(mode,tile)+flat/16,col=bn(mode,tile)+flat%16;
            int64_t sum=0;
            if(row<m&&col<n) {
                mask|=uint32_t(1)<<lane;
                for(int beat=0;beat<k;beat++)sum+=value(true,id,k,beat,row)*value(false,id,k,beat,col);
            }
            require(p.data[lane]==uint32_t(sum),"independent exact32 numeric mismatch");
        }
        require(p.mask==mask,"output mask");
    }
public:
    void reset() {
        top.reset=1;top.cv=0;top.iv=0;top.oready=0;
        for(int i=0;i<4;i++)edge();
        top.reset=0;top.eval();held={};
        require(top.ov==0&&top.idle==3,"reset did not discard work");
    }
    void job(int id,int mode,int k,int m,int n,int kind=0) {
        top.tag=id;top.mode=mode;top.k=k;top.m=m;top.n=n;
        std::array<bool,2> issued{},pending{};
        std::array<int,2> beat{},got{};
        std::array<uint32_t,2> seen{};
        unsigned blocked=0;
        for(unsigned guard=0;guard<100000;guard++) {
            top.cv=0;top.iv=0;top.oready=0;
            for(int d=0;d<2;d++) {
                if(!issued[d])top.cv|=1<<d;
                int target=kind==1?5:(d?2*k:k);
                if(issued[d]&&beat[d]<target) {
                    pending[d]=pending[d]||cycles%5!=0;
                    if(pending[d])top.iv|=1<<d;
                    int logical=beat[d]%k;
                    if(d) {operand(top.a1,true,id,k,logical);operand(top.b1,false,id,k,logical);}
                    else {operand(top.a0,true,id,k,logical);operand(top.b0,false,id,k,logical);}
                }
                if(kind!=2&&(cycles+(d?3:0))%11>=4)top.oready|=1<<d;
            }
            top.eval();
            for(int d=0;d<2;d++) {
                Packet p=packet(d);
                if(held[d])require((top.ov&(1<<d))&&p==previous[d],"stalled output changed");
                held[d]=(top.ov&(1<<d))&&!(top.oready&(1<<d));previous[d]=p;
                if((top.cv&top.cr)&(1<<d)) {issued[d]=true;commands[d]++;}
                if((top.iv&top.ir)&(1<<d)) {beat[d]++;feeds[d]++;pending[d]=false;}
                if((top.ov&(1<<d))&&!(top.oready&(1<<d)))stalls[d]++;
                if((top.ov&top.oready)&(1<<d)) {
                    require(p.index<32&&!(seen[d]&(uint32_t(1)<<p.index)),"duplicate output");
                    check_numeric(p,id,mode,k,m,n);
                    seen[d]|=uint32_t(1)<<p.index;packets[d][p.index]=p;got[d]++;outputs[d]++;
                    if(seen[1-d]&(uint32_t(1)<<p.index)) {
                        require(p==packets[1-d][p.index],"baseline/replay mismatch");comparisons++;
                    }
                }
            }
            if(top.ov==3&&kind==2)blocked++;
            edge();
            if(kind==1&&beat[0]==5&&beat[1]==5)return;
            if(kind==2&&blocked==10)return;
            if(kind==0&&got[0]==32&&got[1]==32) {
                require(top.total0==top.total1,"product total differs");return;
            }
        }
        throw std::runtime_error("bounded compute test timeout");
    }
    void run() {
        reset();int id=0;
        for(int mode=0;mode<3;mode++) {
            int m=mode==0?64:mode==1?32:16,n=mode==0?16:mode==1?32:64;
            job(id++,mode,1,m,n);job(id++,mode,2,7,9);
            job(id++,mode,33,m,n);job(id++,mode,2304,m,n);
        }
        job(20,0,256,64,16,1);reset();
        job(21,2,1,16,64,2);reset();
        job(22,1,257,32,32);
        require(comparisons==416&&commands[0]==15&&commands[1]==15&&
            outputs[0]==416&&outputs[1]==416&&feeds[0]==7283&&feeds[1]==14561&&
            stalls[0]>0&&stalls[1]>0,"incomplete directed coverage");
        std::printf("C10_K_REPLAY_CPP_PASS comparisons=%u commands=%u/%u outputs=%u/%u feeds=%u/%u stalls=%u/%u cycles=%llu\n",
            comparisons,commands[0],commands[1],outputs[0],outputs[1],feeds[0],feeds[1],
            stalls[0],stalls[1],static_cast<unsigned long long>(cycles));
    }
};
int main(int argc,char** argv) {
    Verilated::commandArgs(argc,argv);
    try {Suite suite;suite.run();return 0;}
    catch(const std::exception& e) {std::fprintf(stderr,"C10_K_REPLAY_CPP_FAIL %s\n",e.what());return 1;}
}
