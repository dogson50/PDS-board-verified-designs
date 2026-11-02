// Independent tensor-level INT64 reference; no RTL or computed tensors are loaded.
#include <algorithm>
#include <array>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

using Bytes=std::vector<uint8_t>;
struct View { unsigned tensor,groups,offset; };
struct Layer {
    unsigned id,kind,h,w,sh,sw,cin,cout,k,stride,shift,activation;
    unsigned weight,bias,bytes,gold,raw_gold,quant_gold;
    std::array<View,4> sources;
    View source1;
};
#include "full74_reference_config.h"

static void require(bool ok,const std::string &why) {
    if(!ok) throw std::runtime_error(why);
}
static Bytes load(const std::string &path) {
    std::ifstream stream(path,std::ios::binary|std::ios::ate);
    require(bool(stream),"missing "+path);
    Bytes bytes(size_t(stream.tellg()));
    stream.seekg(0);
    stream.read(reinterpret_cast<char*>(bytes.data()),bytes.size());
    require(bool(stream),"short "+path);
    return bytes;
}
static void save(const std::string &path,const Bytes &bytes) {
    std::ofstream stream(path,std::ios::binary);
    stream.write(reinterpret_cast<const char*>(bytes.data()),bytes.size());
    require(bool(stream),"write "+path);
}
static int s8(uint8_t x) { return x<128?x:int(x)-256; }
static int32_t s32(const Bytes &v,size_t offset) {
    uint32_t x=0;
    for(unsigned b=0;b<4;++b) x|=uint32_t(v.at(offset+b))<<(8*b);
    return int32_t(x);
}
static size_t tile(unsigned y,unsigned x,unsigned c,unsigned h,unsigned w) {
    return ((((c/16*(h/4)+y/4)*(w/4)+x/4)*16+y%4*4+x%4)*16+c%16);
}
static Bytes view(const std::vector<Bytes> &tensors,View v,unsigned h,unsigned w) {
    const auto &source=tensors.at(v.tensor);
    size_t begin=size_t(v.offset)*h*w*16,bytes=size_t(v.groups)*h*w*16;
    require(begin+bytes<=source.size(),"source view not produced");
    return Bytes(source.begin()+begin,source.begin()+begin+bytes);
}
static Bytes input(const std::vector<Bytes> &tensors,const Layer &op) {
    Bytes result;
    for(auto v:op.sources) if(v.groups) {
        auto part=view(tensors,v,op.sh,op.sw);
        result.insert(result.end(),part.begin(),part.end());
    }
    require(result.size()==size_t((op.cin+15)/16)*op.sh*op.sw*16,"incomplete concatenation");
    return result;
}
struct Result { Bytes raw,quant,act; };
static Result compute(const Bytes &a,const Bytes &b,const Bytes &model,
                      const Bytes &lut,const Layer &op) {
    Result r{Bytes(op.kind==1?op.bytes*4:0),Bytes(op.kind==1?op.bytes:0),Bytes(op.bytes)};
    if(op.kind!=1) {
        for(unsigned y=0;y<op.h;++y) for(unsigned x=0;x<op.w;++x)
            for(unsigned c=0;c<op.cout;++c) {
                int value=0;
                if(op.kind==2) {
                    size_t off=tile(y,x,c,op.h,op.w);
                    value=std::max(-128,std::min(127,s8(a.at(off))+s8(b.at(off))));
                } else if(op.kind==3) {
                    value=-128;
                    for(int yy=std::max(0,int(y)-2);yy<std::min(int(op.h),int(y)+3);++yy)
                        for(int xx=std::max(0,int(x)-2);xx<std::min(int(op.w),int(x)+3);++xx)
                            value=std::max(value,s8(a.at(tile(yy,xx,c,op.sh,op.sw))));
                } else {
                    require(op.kind==4,"unknown vector operation");
                    value=s8(a.at(tile(y/2,x/2,c,op.sh,op.sw)));
                }
                r.act.at(tile(y,x,c,op.h,op.w))=uint8_t(value);
            }
        return r;
    }
    unsigned lanes=std::min(16u,op.cin);
    for(unsigned y=0;y<op.h;++y) for(unsigned x=0;x<op.w;++x)
        for(unsigned oc=0;oc<op.cout;oc+=16) {
            int64_t raw[16]={};
            for(unsigned ky=0;ky<op.k;++ky) for(unsigned kx=0;kx<op.k;++kx) {
                int sy=int(y*op.stride+ky)-int(op.k/2);
                int sx=int(x*op.stride+kx)-int(op.k/2);
                if(sy<0||sx<0||sy>=int(op.sh)||sx>=int(op.sw)) continue;
                for(unsigned ic=0;ic<op.cin;++ic) {
                    int av=s8(a[tile(sy,sx,ic,op.sh,op.sw)]);
                    size_t wi=op.weight+oc/16*0x20000+ic/16*4096+
                              ((ky*op.k+kx)*lanes+ic%16)*16;
                    require(wi+16<=model.size(),"weight outside real model");
                    for(unsigned n=0;n<16;++n) raw[n]+=int64_t(av)*s8(model[wi+n]);
                }
            }
            for(unsigned n=0;n<16;++n) {
                require(raw[n]>=INT32_MIN&&raw[n]<=INT32_MAX,"RAW32 overflow");
                int64_t sum=raw[n]+s32(model,op.bias+(oc+n)*4);
                int64_t divisor=int64_t(1)<<op.shift;
                int64_t shifted=sum>=0?sum/divisor:-((-sum+divisor-1)/divisor);
                uint8_t quant=uint8_t(std::max(int64_t(-128),std::min(int64_t(127),shifted)));
                size_t off=tile(y,x,oc+n,op.h,op.w);
                for(unsigned bit=0;bit<4;++bit) r.raw[off*4+bit]=uint32_t(raw[n])>>(8*bit);
                r.quant[off]=quant;
                r.act[off]=op.activation?lut.at(quant):quant;
            }
        }
    return r;
}
static void check_bytes(const Bytes &a,const Bytes &gold,size_t offset,const std::string &label) {
    require(offset+a.size()<=gold.size(),"short golden "+label);
    auto mismatch=std::mismatch(a.begin(),a.end(),gold.begin()+offset);
    require(mismatch.first==a.end(),label+" first mismatch byte"+std::to_string(mismatch.first-a.begin()));
}
int main(int argc,char **argv) {
    try {
        require(argc==4,"output,workload,real MODEL.BIN paths required");
        std::string root=argv[1],data=argv[2];
        auto model=load(argv[3]),lut=load(root+"/silu.bin");
        auto gold=load(data+"/connected_reference.bin");
        auto raw=load(data+"/full_raw_int32.bin"),quant=load(data+"/full_quant_reference.bin");
        for(unsigned phase=0;phase<2;++phase) {
            std::vector<Bytes> tensors(75);
            tensors[0]=phase?load(root+"/input_tile.bin"):Bytes(gold.begin(),gold.begin()+6553600);
            for(const auto &op:layers) {
                auto a=input(tensors,op);
                auto b=op.kind==2?view(tensors,op.source1,op.sh,op.sw):Bytes{};
                auto r=compute(a,b,model,lut,op);
                if(!phase) {
                    check_bytes(r.act,gold,op.gold,"ACT op"+std::to_string(op.id));
                    if(op.kind==1) {
                        check_bytes(r.raw,raw,size_t(op.raw_gold)*4,"RAW op"+std::to_string(op.id));
                        if(op.activation) check_bytes(r.quant,quant,op.quant_gold,"quant op"+std::to_string(op.id));
                        else {
                            require(op.quant_gold==UINT32_MAX,"unexpected head quant oracle contract");
                            require(r.quant==r.act,"unactivated head differs from quantization");
                        }
                    }
                } else save(root+"/op"+std::to_string(op.id)+"_act.bin",r.act);
                tensors[op.id+1]=std::move(r.act);
                std::cout<<(phase?"TARGET_INPUT_ORACLE":"ORIGINAL_RAW_QUANT_ACT_PASS")
                         <<" op="<<op.id<<" bytes="<<op.bytes<<std::endl;
            }
        }
        std::cout<<"PASS_REFERENCE_ORIGINAL74_AND_TARGET74_NOT_RTL_OR_BOARD"<<std::endl;
    } catch(const std::exception &e) {
        std::cerr<<"REFERENCE_FAIL "<<e.what()<<std::endl;
        return 1;
    }
}
