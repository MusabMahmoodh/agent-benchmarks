import time, json, hashlib

def loop_append(n):
    xs = []
    for i in range(n):
        xs.append(i * 2)
    return len(xs)

def comprehension(n):
    return len([i * 2 for i in range(n)])

def dict_int(n):
    d = {}
    for i in range(n):
        d[i] = i
    t = 0
    for i in range(n):
        t += d[i]
    return t

def list_index(n):
    d = [0] * n
    for i in range(n):
        d[i] = i
    t = 0
    for i in range(n):
        t += d[i]
    return t

def str_plus(n):
    s = ""
    for i in range(n):
        s += "ab"
    return len(s)

def str_join(n):
    parts = []
    for i in range(n):
        parts.append("ab")
    return len("".join(parts))

def gen_sum(n):
    return sum(i for i in range(n))

def list_sum(n):
    return sum([i for i in range(n)])

def use_enumerate(n):
    xs = list(range(n)); t = 0
    for j, x in enumerate(xs):
        t += j + x
    return t

def use_index(n):
    xs = list(range(n)); t = 0
    for j in range(len(xs)):
        t += j + xs[j]
    return t

def use_zip(n):
    xs = list(range(n)); ys = list(range(n)); t = 0
    for x, y in zip(xs, ys):
        t += x + y
    return t

def use_zip_index(n):
    xs = list(range(n)); ys = list(range(n)); t = 0
    for j in range(len(xs)):
        t += xs[j] + ys[j]
    return t

def dumps(n):
    t = 0
    for i in range(n):
        t += len(json.dumps({"key": "k-0123456789", "src": "a12", "dst": "a7", "amt": i, "ok": True, "id": 123456, "at": "2026-12-11T14:00:00.000Z", "cur": "USD", "bal": 98750, "note": ""}))
    return t

def pbkdf2(n):
    t = 0
    for i in range(n):
        t += len(hashlib.pbkdf2_hmac("sha256", b"correct horse", b"0123456789abcdef", 60000))
    return t

def bench(label, n, reps, f):
    times = []
    for r in range(reps):
        t = time.perf_counter(); check = f(n)
        times.append((time.perf_counter() - t) / n * 1e9)
    times.sort()
    print(json.dumps({"label": label, "n": n, "reps": reps, "min_ns": round(times[0], 2), "median_ns": round(times[len(times) // 2], 2), "max_ns": round(times[-1], 2), "check": check}))

n = 1000000
for label, nn, reps, f in [("loop_append", n, 7, loop_append), ("comprehension", n, 7, comprehension), ("dict_int", n, 7, dict_int), ("list_index", n, 7, list_index), ("str_plus", 200000, 7, str_plus), ("str_join", 200000, 7, str_join), ("gen_sum", n, 7, gen_sum), ("list_sum", n, 7, list_sum), ("use_enumerate", n, 7, use_enumerate), ("use_index", n, 7, use_index), ("use_zip", n, 7, use_zip), ("use_zip_index", n, 7, use_zip_index), ("json_dumps_10_fields", 100000, 7, dumps), ("pbkdf2_60000_rounds", 5, 5, pbkdf2)]:
    bench(label, nn, reps, f)
