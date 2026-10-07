#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include "micro_speech_data.h"
#include "tensorflow/lite/micro/kernels/internal/reference/integer_ops/depthwise_conv.h"
#include "tensorflow/lite/micro/kernels/internal/reference/integer_ops/fully_connected.h"
#include "tensorflow/lite/micro/kernels/internal/reference/softmax.h"

using namespace tflite::micro;
static int8_t features[1960], activation[4000], logits[4], output[4];

#ifdef MICRO_SPEECH_HOST
static void command(uint32_t) {}
static uint32_t cycles() { return 0; }
static uint32_t retired() { return 0; }
static void put_char(char c) { putchar(c); }
#else
static void command(uint32_t v) { asm volatile("csrw dscratch, %0" : : "r"(v) : "memory"); }
static uint32_t cycles() { uint32_t v; asm volatile("csrr %0, mcycle" : "=r"(v) : : "memory"); return v; }
static uint32_t retired() { uint32_t v; asm volatile("csrr %0, minstret" : "=r"(v) : : "memory"); return v; }
static void put_char(char c) { command(0x01000000u | uint8_t(c)); }
extern "C" void *memcpy(void *dst, const void *src, size_t n) {
    for (size_t i = 0; i < n; ++i) static_cast<char *>(dst)[i] = static_cast<const char *>(src)[i];
    return dst;
}
extern "C" void *memset(void *dst, int c, size_t n) {
    for (size_t i = 0; i < n; ++i) static_cast<char *>(dst)[i] = c;
    return dst;
}
#endif

static void text(const char *p) { while (*p) put_char(*p++); }
static void number(uint32_t n) {
    char b[10]; unsigned i = 0;
    do { b[i++] = char('0' + n % 10); n /= 10; } while (n);
    while (i) put_char(b[--i]);
}
static void metric(const char *name, uint32_t value) { text(name); number(value); }
#ifndef MICRO_SPEECH_HOST
extern "C" __attribute__((noreturn)) void abort() {
    text("MICRO_SPEECH_FAIL\n"); command(1); for (;;) {}
}
#endif

static uint32_t hash(const int8_t *p, unsigned n) {
    uint32_t h = 2166136261u;
    for (unsigned i = 0; i < n; ++i) h = (h ^ uint8_t(p[i])) * 16777619u;
    return h;
}

static void inference() {
    const int32_t input_dims[] = {1, 49, 40, 1}, dw_dims[] = {1, 10, 8, 8};
    const int32_t activation_dims[] = {1, 25, 20, 8}, dw_bias_dims[] = {8};
    const int32_t fc_dims[] = {4, 4000}, output_dims[] = {1, 4}, fc_bias_dims[] = {4};
    const RuntimeShape in_shape(4, input_dims), filter_shape(4, dw_dims);
    const RuntimeShape act_shape(4, activation_dims), bias_shape(1, dw_bias_dims);
    const RuntimeShape fc_shape(2, fc_dims), out_shape(2, output_dims), fb_shape(1, fc_bias_dims);
    DepthwiseParams dw = {};
    dw.padding_values.height = 4; dw.padding_values.width = 3;
    dw.stride_height = dw.stride_width = 2;
    dw.dilation_height_factor = dw.dilation_width_factor = 1;
    dw.depth_multiplier = 8; dw.input_offset = 128; dw.output_offset = -128;
    dw.quantized_activation_min = -128; dw.quantized_activation_max = 127;
    reference_integer_ops::DepthwiseConvPerChannel(dw, dw_multiplier, dw_shift,
        in_shape, features, filter_shape, dw_weights, bias_shape, dw_bias, act_shape, activation);

    FullyConnectedParams fc = {};
    fc.input_offset = 128; fc.output_offset = 14;
    fc.output_multiplier = fc_quant[0]; fc.output_shift = fc_quant[1];
    fc.quantized_activation_min = -128; fc.quantized_activation_max = 127;
    reference_integer_ops::FullyConnected(fc, act_shape, activation, fc_shape,
        fc_weights, fb_shape, fc_bias, out_shape, logits);

    SoftmaxParams sm = {};
    sm.input_multiplier = sm_quant[0]; sm.input_left_shift = sm_quant[1]; sm.diff_min = sm_quant[2];
    reference_ops::Softmax(sm, out_shape, logits, out_shape, output);
}

int main() {
    for (unsigned fixture = 0; fixture < 3; ++fixture) {
        for (unsigned i = 0; i < 1960; ++i)
            features[i] = fixture == 0 ? -128 : fixture == 1 ? 0 : int((i * 37 + 11) % 256) - 128;
        command(0x02000000u);
        const uint32_t c0 = cycles(), r0 = retired();
        inference();
        const uint32_t r1 = retired(), c1 = cycles();
        command(0x03000000u);
        const uint32_t h = hash(activation, 4000);
        if (h != expected_dw_hash[fixture]) {
            metric("DW_HASH_MISMATCH fixture=", fixture); metric(" got=", h); put_char('\n'); abort();
        }
        for (unsigned i = 0; i < 4; ++i)
            if (logits[i] != expected_logits[fixture * 4 + i] || output[i] != expected_output[fixture * 4 + i]) abort();
        metric("MICRO_SPEECH_METRICS fixture=", fixture);
        metric(" cycles=", c1-c0); metric(" retired=", r1-r0); metric(" dw_hash=", h);
        text(" output=");
        for (unsigned i = 0; i < 4; ++i) {
            if (i) put_char(',');
            if (output[i] < 0) { put_char('-'); number(-int(output[i])); } else number(output[i]);
        }
        put_char('\n');
    }
    text("MICRO_SPEECH_INFERENCE_PASS fixtures=3\n");
    command(0x04000000u);
    command(0);
    return 0;
}
