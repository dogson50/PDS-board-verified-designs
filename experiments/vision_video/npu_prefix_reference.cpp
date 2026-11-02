// Independent scalar INT64 convolution, checked against frozen RAW/quant/ACT.
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

using Bytes = std::vector<uint8_t>;
static void require(bool ok, const std::string &message) {
    if (!ok) throw std::runtime_error(message);
}
static Bytes load(const std::string &name, size_t offset, size_t count) {
    std::ifstream stream(name, std::ios::binary);
    require(bool(stream), "missing " + name);
    stream.seekg(offset);
    Bytes data(count);
    stream.read(reinterpret_cast<char *>(data.data()), count);
    require(bool(stream), "short " + name);
    return data;
}
static void save(const std::string &name, const Bytes &data) {
    std::ofstream stream(name, std::ios::binary);
    stream.write(reinterpret_cast<const char *>(data.data()), data.size());
    require(bool(stream), "write " + name);
}
static size_t tile(unsigned y, unsigned x, unsigned c, unsigned h, unsigned w) {
    return ((((c / 16 * (h / 4) + y / 4) * (w / 4) + x / 4) * 16 +
             (y % 4) * 4 + x % 4) * 16 + c % 16);
}
static int s8(uint8_t value) { return value < 128 ? value : int(value) - 256; }
static int32_t s32(const Bytes &bytes, size_t offset) {
    uint32_t value = 0;
    for (unsigned i = 0; i < 4; ++i) value |= uint32_t(bytes.at(offset+i)) << (8*i);
    return int32_t(value);
}
struct Layer { unsigned h, w, cin, cout, shift; size_t weight, bias; };
struct Result { Bytes raw, quant, act; };
static Result conv(const Bytes &input, const Bytes &weights,
                   const Bytes &lut, Layer layer) {
    unsigned h = layer.h, w = layer.w;
    size_t count = size_t(h) * w * layer.cout;
    Result result{Bytes(count*4), Bytes(count), Bytes(count)};
    for (unsigned y = 0; y < h; ++y) for (unsigned x = 0; x < w; ++x)
        for (unsigned c = 0; c < layer.cout; ++c) {
            int64_t raw = 0;
            for (unsigned ky = 0; ky < 3; ++ky) for (unsigned kx = 0; kx < 3; ++kx) {
                int sy = int(2*y + ky) - 1, sx = int(2*x + kx) - 1;
                if (sy < 0 || sx < 0 || sy >= int(2*h) || sx >= int(2*w)) continue;
                for (unsigned ic = 0; ic < layer.cin; ++ic) {
                    size_t wi = layer.weight + (c / 16) * 2304 +
                                ((ky * 3 + kx) * layer.cin + ic) * 16 + c % 16;
                    raw += s8(input.at(tile(sy, sx, ic, h*2, w*2))) * s8(weights.at(wi));
                }
            }
            require(raw >= INT32_MIN && raw <= INT32_MAX, "RAW32 overflow");
            int64_t sum = raw + s32(weights, layer.bias + c * 4);
            int64_t divisor = int64_t(1) << layer.shift;
            int64_t shifted = sum >= 0 ? sum/divisor : -((-sum+divisor-1)/divisor);
            int quant = int(std::max(int64_t(-128), std::min(int64_t(127), shifted)));
            size_t out = tile(y, x, c, h, w);
            for (unsigned b = 0; b < 4; ++b) result.raw[out*4+b] = uint32_t(raw) >> (8*b);
            result.quant[out] = uint8_t(quant);
            result.act[out] = lut.at(uint8_t(quant));
        }
    return result;
}
int main(int argc, char **argv) {
    try {
        require(argc == 3, "fixture and frozen workload directories required");
        std::string root = argv[1], frozen = argv[2];
        auto weights = load(root + "/weights.bin", 0, 5232);
        auto lut = load(root + "/silu.bin", 0, 256);
        Layer layers[2] = {{320,320,3,16,6,0,432}, {160,160,16,32,5,496,5104}};
        // The original input and every RAW/quant/activation byte must agree
        // before this implementation may generate a new colorbar oracle.
        auto input = load(frozen + "/connected_reference.bin", 0, 6553600);
        for (unsigned op = 0; op < 2; ++op) {
            auto result = conv(input, weights, lut, layers[op]);
            size_t offset = op ? 1638400 : 0;
            require(result.raw == load(frozen+"/full_raw_int32.bin", offset*4, result.raw.size()), "frozen RAW op"+std::to_string(op));
            require(result.quant == load(frozen+"/full_quant_reference.bin", offset, result.quant.size()), "frozen quant op"+std::to_string(op));
            require(result.act == load(frozen+"/connected_reference.bin", 6553600+offset, result.act.size()), "frozen ACT op"+std::to_string(op));
            input = result.act;
            std::cout << "PREFIX_ORIGINAL_RAW_QUANT_ACT_PASS op=" << op << " bytes=" << input.size() << std::endl;
        }
        input = load(root + "/input_tile.bin", 0, 6553600);
        for (unsigned op = 0; op < 2; ++op) {
            auto result = conv(input, weights, lut, layers[op]);
            auto prefix = root + "/op" + std::to_string(op);
            save(prefix+"_raw.bin", result.raw);
            save(prefix+"_quant.bin", result.quant);
            save(prefix+"_act.bin", result.act);
            input = result.act;
            std::cout << "PREFIX_COLORBAR_ORACLE_GENERATED op=" << op << " bytes=" << input.size() << std::endl;
        }
        return 0;
    } catch (const std::exception &error) {
        std::cerr << "PREFIX_REFERENCE_FAIL " << error.what() << std::endl;
        return 1;
    }
}
