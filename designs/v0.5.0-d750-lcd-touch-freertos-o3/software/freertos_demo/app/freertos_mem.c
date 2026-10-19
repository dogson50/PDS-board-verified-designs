#include <stddef.h>

void *memset(void *destination, int value, size_t count)
{
    unsigned char *out = (unsigned char *)destination;
    unsigned char byte = (unsigned char)value;
    while (count-- != 0u) {
        *out++ = byte;
    }
    return destination;
}

void *memcpy(void *destination, const void *source, size_t count)
{
    unsigned char *out = (unsigned char *)destination;
    const unsigned char *in = (const unsigned char *)source;
    while (count-- != 0u) {
        *out++ = *in++;
    }
    return destination;
}
