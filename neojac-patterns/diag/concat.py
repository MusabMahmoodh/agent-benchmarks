import time
def grow(n):
    s = ""
    for i in range(n): s += "ab"
    return len(s)
for n in (100, 1000, 10000, 50000, 100000, 200000, 400000):
    best = 1e9
    for r in range(5):
        t = time.perf_counter(); grow(n); best = min(best, (time.perf_counter() - t) / n * 1e9)
    print("cpython n", n, "ns per append", round(best, 1))
