#include <stdint.h>
uint64_t fixed_loop(uint64_t count) {
    uint64_t value=0;
    __asm__ volatile("1: add %0,%0,#1\n subs %1,%1,#1\n b.ne 1b\n"
                     : "+r"(value), "+r"(count) : : "cc");
    return value;
}
