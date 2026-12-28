// Checks the lowering of sat.add on every pair of 8-bit inputs.
//
// sat_add is the function in sat_check.mlir after it has been lowered to
// LLVM IR. reference is what sat.add is supposed to mean.

#include <stdio.h>

signed char sat_add(signed char a, signed char b);

static int reference(int a, int b) {
    int sum = a + b;
    if (sum > 127) return 127;
    if (sum < -128) return -128;
    return sum;
}

int main(void) {
    for (int a = -128; a <= 127; a++) {
        for (int b = -128; b <= 127; b++) {
            int expected = reference(a, b);
            int got = sat_add((signed char)a, (signed char)b);
            if (got != expected) {
                printf("MISMATCH at a=%d, b=%d: sat.add means %d, lowered code gives %d\n",
                       a, b, expected, got);
                return 1;
            }
        }
    }
    printf("all 65536 input pairs agree\n");
    return 0;
}
