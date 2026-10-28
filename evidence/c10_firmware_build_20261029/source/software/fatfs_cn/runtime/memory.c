/* Minimal freestanding C library routines used by FatFs.
 * The firmware is linked with -nodefaultlibs, so these small routines are
 * provided locally instead of pulling in a hosted libc implementation. */

#include <stddef.h>

__attribute__((used,externally_visible))
void *memset(void *destination, int value, size_t count)
{
    unsigned char *bytes = (unsigned char *)destination;
    unsigned char fill = (unsigned char)value;

    while (count-- != 0u) {
        *bytes++ = fill;
    }
    return destination;
}

__attribute__((used,externally_visible))
void *memcpy(void *destination, const void *source, size_t count)
{
    unsigned char *dst = (unsigned char *)destination;
    const unsigned char *src = (const unsigned char *)source;

    while (count-- != 0u) {
        *dst++ = *src++;
    }
    return destination;
}

int memcmp(const void *left, const void *right, size_t count)
{
    const unsigned char *a = (const unsigned char *)left;
    const unsigned char *b = (const unsigned char *)right;

    while (count-- != 0u) {
        if (*a != *b) {
            return (*a < *b) ? -1 : 1;
        }
        ++a;
        ++b;
    }
    return 0;
}

char *strchr(const char *text, int character)
{
    char wanted = (char)character;

    while (*text != '\0') {
        if (*text == wanted) {
            return (char *)text;
        }
        ++text;
    }
    return (wanted == '\0') ? (char *)text : (char *)0;
}
