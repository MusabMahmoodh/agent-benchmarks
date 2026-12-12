import from stdjac { AccessLevel, grant, remove }

node Plain {
    has key: str,
        s: str = "",
        n: int = 0,
        b: bool = False,
        small: i32 = 0,
        tiny: u8 = 0;
}

node Mixed {
    has key: str,
        f: float = 0.0,
        items: list[int] = [],
        note: str | None = None,
        big: i128 = 0;
}

edge Weighs: Plain --> Plain {
    has w: int = 0;
}

def plain(key: str) -> Plain {
    for p in [root.shared --> [?:Plain]] {
        if p.key == key {
            return p;
        }
    }
    raise ValueError("no " + key);
}

def mixed(key: str) -> Mixed {
    for p in [root.shared --> [?:Mixed]] {
        if p.key == key {
            return p;
        }
    }
    raise ValueError("no " + key);
}

def:pub ping -> str {
    return "ok";
}

def:pub make(key: str) -> bool {
    root.shared ++> Plain(key=key);
    root.shared ++> Mixed(key=key);
    return True;
}

def:pub put(key: str, field: str, v: int) -> bool {
    p = plain(key);
    m = mixed(key);
    if field == "s" {
        p.s = "v" + str(v);
    } elif field == "n" {
        p.n = v;
    } elif field == "b" {
        p.b = v % 2 == 1;
    } elif field == "small" {
        p.small = i32(v - 3);
    } elif field == "tiny" {
        p.tiny = u8(v);
    } elif field == "f" {
        m.f = v / 4;
    } elif field == "items" {
        m.items.append(v);
        m.big = i128(v);
    } elif field == "note" {
        m.note = None if v == 0 else "n" + str(v);
    }
    return True;
}

def:pub put_then_fail(key: str, v: int) -> bool {
    p = plain(key);
    p.n = v;
    p.s = "lost";
    mixed(key).items.append(v);
    raise ValueError("on purpose");
}

def:pub bump(key: str) -> int {
    p = plain(key);
    p.n += 1;
    return p.n;
}

def:pub link(a: str, b: str, w: int) -> bool {
    x = plain(a);
    y = plain(b);
    for e in [edge x ->:Weighs:-> y] {
        e.w = w;
        return True;
    }
    x +>:Weighs(w=w):+> y;
    return True;
}

def:pub unlink(a: str, b: str) -> bool {
    x = plain(a);
    y = plain(b);
    x del --> y;
    return True;
}

def:pub allow(key: str, level: int) -> bool {
    grant(plain(key), AccessLevel(level));
    return True;
}

def:pub drop(key: str) -> bool {
    remove(plain(key));
    remove(mixed(key));
    return True;
}

def:pub state -> list[str] {
    out: list[str] = [];
    for p in [root.shared --> [?:Plain]] {
        out.append(f"P {p.key} {p.s} {p.n} {p.b} {int(p.small)} {int(p.tiny)}");
        for q in [p ->:Weighs:->] {
            for e in [edge p ->:Weighs:-> q] {
                out.append(f"E {p.key} {q.key} {e.w}");
            }
        }
    }
    for m in [root.shared --> [?:Mixed]] {
        out.append(f"M {m.key} {m.f} {m.items} {m.note} {m.big}");
    }
    return sorted(out);
}
