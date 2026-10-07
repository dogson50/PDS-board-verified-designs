#include <stdint.h>

#ifndef MODEL_REPEAT
#define MODEL_REPEAT 1
#endif

#define PROFILE_START 0x02000000u
#define PROFILE_END   0x03000000u
#define SIM_PASS       0x04000000u

#define INPUT_ROWS 49
#define INPUT_COLS 40
#define KERNEL_SIZE 3
#define CHANNELS 4
#define OUT_ROWS 24
#define OUT_COLS 19
#define CLASSES 4

static int8_t input[INPUT_ROWS * INPUT_COLS];
static int8_t conv_output[OUT_ROWS * OUT_COLS * CHANNELS];
static int32_t pooled[CHANNELS];
static int32_t logits[CLASSES];
static volatile int32_t result_sink;

static const int8_t conv_weights[CHANNELS][KERNEL_SIZE][KERNEL_SIZE] = {
    {{-4, -2, 0}, {-1, 1, 3}, {2, 4, -3}},
    {{1, 3, -4}, {4, -2, 0}, {-3, 2, 4}},
    {{-2, 0, 2}, {4, -3, -1}, {1, 3, -4}},
    {{3, -4, 2}, {-1, 4, -2}, {0, -3, 1}}
};
static const int32_t conv_bias[CHANNELS] = {1, -2, 3, -1};
static const int8_t fc_weights[CLASSES][CHANNELS] = {
    {-5, -2, 1, 4},
    {2, 5, -3, 0},
    {-1, 2, 5, -4},
    {4, -3, 0, 3}
};
static const int32_t fc_bias[CLASSES] = {-2, -1, 0, 1};

static inline uint32_t read_mcycle(void)
{
    uint32_t value;
    asm volatile ("csrr %0, mcycle" : "=r"(value));
    return value;
}

static inline uint32_t read_minstret(void)
{
    uint32_t value;
    asm volatile ("csrr %0, minstret" : "=r"(value));
    return value;
}

static inline void sim_putc(char value)
{
    uint32_t command = 0x01000000u | (uint8_t)value;
    asm volatile ("csrw dscratch, %0" : : "r"(command));
}

static inline void sim_exit(uint32_t code)
{
    asm volatile ("csrw dscratch, %0" : : "r"(code));
}

static inline void sim_pass(void)
{
    asm volatile ("csrw dscratch, %0" : : "r"(SIM_PASS));
}

static inline void sim_profile_marker(uint32_t marker)
{
    asm volatile ("csrw dscratch, %0" : : "r"(marker));
}

static void print_text(const char *text)
{
    while (*text)
        sim_putc(*text++);
}

static void print_u32(uint32_t value)
{
    char buffer[10];
    unsigned length = 0;

    if (value == 0) {
        sim_putc('0');
        return;
    }
    while (value != 0) {
        buffer[length++] = (char)('0' + (value % 10));
        value /= 10;
    }
    while (length != 0)
        sim_putc(buffer[--length]);
}

static void print_i32(int32_t value)
{
    if (value < 0) {
        sim_putc('-');
        print_u32((uint32_t)(-(value + 1)) + 1u);
    } else {
        print_u32((uint32_t)value);
    }
}

static void init_input(void)
{
    unsigned row;
    unsigned col;

    for (row = 0; row < INPUT_ROWS; row++) {
        for (col = 0; col < INPUT_COLS; col++) {
            input[row * INPUT_COLS + col] =
                (int8_t)(((row * 3u + col * 5u) % 17u) - 8);
        }
    }
}

static int run_operator_graph(void)
{
    unsigned row;
    unsigned col;
    unsigned channel;
    unsigned kr;
    unsigned kc;
    unsigned cls;
    int best_class = 0;

    for (row = 0; row < OUT_ROWS; row++) {
        for (col = 0; col < OUT_COLS; col++) {
            for (channel = 0; channel < CHANNELS; channel++) {
                int32_t acc = conv_bias[channel];
                for (kr = 0; kr < KERNEL_SIZE; kr++) {
                    for (kc = 0; kc < KERNEL_SIZE; kc++) {
                        unsigned input_row = row * 2u + kr;
                        unsigned input_col = col * 2u + kc;
                        acc += (int32_t)input[input_row * INPUT_COLS + input_col] *
                               (int32_t)conv_weights[channel][kr][kc];
                    }
                }
                if (acc < 0)
                    acc = 0;
                if (acc > 127)
                    acc = 127;
                conv_output[(row * OUT_COLS + col) * CHANNELS + channel] =
                    (int8_t)acc;
            }
        }
    }

    for (channel = 0; channel < CHANNELS; channel++) {
        int32_t sum = 0;
        for (row = 0; row < OUT_ROWS; row++) {
            for (col = 0; col < OUT_COLS; col++) {
                sum += conv_output[(row * OUT_COLS + col) * CHANNELS + channel];
            }
        }
        pooled[channel] = sum / (OUT_ROWS * OUT_COLS);
    }

    for (cls = 0; cls < CLASSES; cls++) {
        int32_t acc = fc_bias[cls];
        for (channel = 0; channel < CHANNELS; channel++)
            acc += pooled[channel] * (int32_t)fc_weights[cls][channel];
        logits[cls] = acc;
        if (acc > logits[best_class])
            best_class = (int)cls;
    }

    result_sink = logits[0] + logits[1] + logits[2] + logits[3] + best_class;
    return best_class;
}

static void report_metrics(uint32_t start_cycle,
                           uint32_t end_cycle,
                           uint32_t start_retired,
                           uint32_t end_retired,
                           int best_class)
{
    uint32_t cycles = end_cycle - start_cycle;
    uint32_t retired = end_retired - start_retired;
    uint32_t cpi_x1000 = retired ? (uint32_t)(((uint64_t)cycles * 1000u) / retired) : 0;
    int32_t checksum = result_sink;
    unsigned cls;

    print_text("AI_OPERATOR_GRAPH_METRICS model=micro_speech_graph_smoke cycles=");
    print_u32(cycles);
    print_text(" retired=");
    print_u32(retired);
    print_text(" cpi_x1000=");
    print_u32(cpi_x1000);
    print_text(" class=");
    print_u32((uint32_t)best_class);
    print_text(" checksum=");
    print_i32(checksum);
    print_text(" logits=");
    for (cls = 0; cls < CLASSES; cls++) {
        if (cls != 0)
            sim_putc(',');
        print_i32(logits[cls]);
    }
    print_text("\n");
}

int main(void)
{
    uint32_t start_cycle;
    uint32_t end_cycle;
    uint32_t start_retired;
    uint32_t end_retired;
    int best_class = -1;
    unsigned repeat;

    init_input();
    start_cycle = read_mcycle();
    start_retired = read_minstret();
    sim_profile_marker(PROFILE_START);
    for (repeat = 0; repeat < MODEL_REPEAT; repeat++)
        best_class = run_operator_graph();
    sim_profile_marker(PROFILE_END);
    end_retired = read_minstret();
    end_cycle = read_mcycle();

    report_metrics(start_cycle, end_cycle, start_retired, end_retired, best_class);
    if (best_class == 1 && result_sink == 133) {
        print_text("AI_OPERATOR_GRAPH_PASS\n");
        sim_pass();
        sim_exit(0);
    } else {
        print_text("AI_OPERATOR_GRAPH_FAIL\n");
        sim_putc('F');
        sim_exit(1);
    }
    return 0;
}
