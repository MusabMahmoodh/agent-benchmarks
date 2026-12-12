import time;

def grow(n: int) -> int {
    s = "";
    for i in range(n) {
        s += "ab";
    }
    return len(s);
}

with entry {
    for n in [100, 1000, 10000, 50000, 100000, 200000, 400000] {
        best = 1000000000.0;
        for r in range(5) {
            t = time.perf_counter();
            grow(n);
            best = min(best, (time.perf_counter() - t) / n * 1000000000.0);
        }
        print("neojac n", n, "ns per append", round(best, 1));
    }
}
