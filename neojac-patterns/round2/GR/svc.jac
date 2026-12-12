import threading;

obj TxView {
    has key: str,
        src: str,
        dst: str,
        amt: int;
}

node Acct {
    has aid: str,
        bal: int = 0;
}

node Tx {
    has key: str,
        src: str,
        dst: str,
        amt: int;
}

node Stats {
    has txs: int = 0;
}

glob index: dict[str, Acct] = {},
     stats: list[Stats] = [],
     guard: threading.Lock = threading.Lock();

def load -> None {
    if len(stats) == 0 {
        for a in [root.shared --> [?:Acct]] {
            index[a.aid] = a;
        }
        for s in [root.shared --> [?:Stats]] {
            stats.append(s);
        }
        if len(stats) == 0 {
            s = Stats();
            root.shared ++> s;
            stats.append(s);
        }
    }
}

def find(want: str) -> Acct | None {
    load();
    return index.get(want);
}

def view(t: Tx) -> TxView {
    return TxView(key=t.key, src=t.src, dst=t.dst, amt=t.amt);
}

def record(a: Acct, b: Acct, amt: int, key: str) -> None {
    t = Tx(key=key, src=a.aid, dst=b.aid, amt=amt);
    a ++> t;
    b ++> t;
    stats[0].txs += 1;
}

def move(a: Acct, b: Acct, amt: int, key: str) -> bool {
    with guard {
        if a.bal < amt {
            return False;
        }
        a.bal -= amt;
        b.bal += amt;
        record(a, b, amt, key);
    }
    return True;
}

def:pub ping -> str {
    return "ok";
}

def:pub setup(n: int, start: int) -> int {
    load();
    for i in range(n) {
        a = Acct(aid="a" + str(i), bal=start);
        root.shared ++> a;
        index[a.aid] = a;
    }
    return len(index);
}

def:pub seed(first: int, count: int, n: int) -> int {
    load();
    for i in range(first, first + count) {
        a = index["a" + str(i % n)];
        b = index["a" + str((i + 1) % n)];
        move(a, b, 0, "s" + str(i));
    }
    return stats[0].txs;
}

def:pub transfer(src: str, dst: str, amt: int, key: str) -> bool {
    a = find(src);
    b = find(dst);
    if a is None or b is None or a is b or amt <= 0 {
        return False;
    }
    return move(a, b, amt, key);
}

def:pub balance(aid: str) -> int {
    a = find(aid);
    if a is None {
        return -1;
    }
    return a.bal;
}

def:pub recent(aid: str, k: int) -> list[TxView] {
    a = find(aid);
    if a is None {
        return [];
    }
    txs = [a --> [?:Tx]];
    out: list[TxView] = [];
    i = len(txs) - 1;
    while i >= 0 and len(out) < k {
        out.append(view(txs[i]));
        i -= 1;
    }
    return out;
}

def:pub audit -> dict[str, int] {
    load();
    total = 0;
    for a in index.values() {
        total += a.bal;
    }
    return {"accounts": len(index), "total": total, "txs": stats[0].txs};
}

def:pub bulk(k: int) -> list[TxView] {
    return [TxView(key="r" + str(i), src="a0", dst="a1", amt=i) for i in range(k)];
}

def:pub mesh(first: int, count: int, n: int) -> int {
    load();
    for i in range(first, first + count) {
        a = index["a" + str(i % n)];
        b = index["a" + str((i * 7919 + (i // n) * 101 + 13) % n)];
        if a is not b {
            move(a, b, 0, "s" + str(i));
        }
    }
    return stats[0].txs;
}

def:pub within(aid: str, hops: int) -> list[str] {
    load();
    seen: dict[str, bool] = {aid: True};
    front: list[str] = [aid];
    for h in range(hops) {
        further: list[str] = [];
        for x in front {
            for t in [index[x] --> [?:Tx]] {
                for other in [t.src, t.dst] {
                    if other not in seen {
                        seen[other] = True;
                        further.append(other);
                    }
                }
            }
        }
        front = further;
    }
    return sorted(seen.keys());
}
