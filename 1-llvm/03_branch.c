int f(int);
int g(int);

int pick(int c, int x) {
    int r;
    if (c)
        r = f(x);
    else
        r = g(x);
    return r;
}
