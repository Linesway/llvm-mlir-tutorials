struct point {
    int x;
    int y;
};

int get_y(struct point *p) {
    return p->y;
}

void set(int *a, long long i, int v) {
    a[i] = v;
}
