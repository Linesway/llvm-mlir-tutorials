#include <stdio.h>

int mymax(int, int);
int sum_to(int);

int main(void) {
    printf("mymax(3, 9)  = %d\n", mymax(3, 9));
    printf("mymax(-2, -5) = %d\n", mymax(-2, -5));
    printf("sum_to(5)    = %d\n", sum_to(5));
    printf("sum_to(0)    = %d\n", sum_to(0));
    return 0;
}
