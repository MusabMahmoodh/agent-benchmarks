impl need_num(d: dict[str, any], k: str) -> float {
    v: any = d.get(k);
    if isinstance(v, bool) {
        raise Bad(k + " must be a finite number");
    }
    if isinstance(v, float) and math.isfinite(v) {
        return v;
    }
    if isinstance(v, int) {
        return float(v);
    }
    raise Bad(k + " must be a finite number");
}

impl opt_num(d: dict[str, any], k: str) -> float | None {
    if k not in d {
        return None;
    }
    return need_num(d, k);
}

impl opt_text(d: dict[str, any]) -> str | None {
    if "text" not in d {
        return None;
    }
    v: any = d["text"];
    if isinstance(v, str) and len(v) <= 2000 {
        return v;
    }
    raise Bad("text must be a string of at most 2000 characters");
}

impl opt_color(d: dict[str, any]) -> str | None {
    if "color" not in d {
        return None;
    }
    v: any = d["color"];
    if isinstance(v, str) and color_re.fullmatch(v) is not None {
        return v;
    }
    raise Bad("color must look like #rrggbb");
}

impl opt_frame(b: Board, d: dict[str, any], more: dict[str, bool], me: str) -> str | None {
    if "frameId" not in d {
        return None;
    }
    v: any = d["frameId"];
    if v is None {
        return "";
    }
    if isinstance(v, str) and v != me {
        if more.get(v, False) {
            return v;
        }
        f = b.shapes.get(v);
        if f is not None and f.kind == "frame" {
            return v;
        }
    }
    raise Bad("frameId must be the id of a frame on this board, or null");
}

impl opt_opid(d: dict[str, any]) -> str | None {
    v: any = d.get("opId");
    if v is None {
        return None;
    }
    if isinstance(v, str) and len(v) <= 64 {
        return v;
    }
    raise Bad("opId must be a string of at most 64 characters");
}

impl opt_id(d: dict[str, any]) -> str | None {
    v: any = d.get("id");
    if v is None {
        return None;
    }
    if isinstance(v, str) and id_re.fullmatch(v) is not None {
        return v;
    }
    raise Bad("id must be 8 to 64 characters of A-Z, a-z, 0-9, _ and -");
}

impl read_shape(b: Board, d: dict[str, any], sid: str, more: dict[str, bool]) -> Shape {
    kind: any = d.get("type");
    if not isinstance(kind, str) or kind not in kinds {
        raise Bad("type must be one of rect, ellipse, sticky, line, frame");
    }
    s = Shape(
        id=sid,
        kind=kind,
        x=need_num(d, "x"),
        y=need_num(d, "y"),
        w=need_num(d, "w"),
        h=need_num(d, "h"),
    );
    text = opt_text(d);
    if text is not None {
        s.text = text;
    }
    color = opt_color(d);
    if color is not None {
        s.color = color;
    }
    frame = opt_frame(b, d, more, sid);
    if frame is not None {
        s.frame = frame;
    }
    return s;
}

impl emit_shape(b: Board, s: Shape, uid: str, opid: str | None) {
    b.seq += 1;
    if s.ord == 0 {
        s.ord = b.seq;
    }
    s.render();
    data = '{"kind":"shape","seq":' + str(b.seq) + ',"shape":' + s.js + ',"by":' + json.dumps(uid);
    if opid is not None {
        data += ',"opId":' + json.dumps(opid);
    }
    data += "}";
    add_change(b.id, b.seq, data);
    put_shape(b.id, s);
    send_all(b, data);
}

impl emit_delete(b: Board, sid: str, uid: str) {
    b.seq += 1;
    data = '{"kind":"delete","seq":'
        + str(b.seq)
        + ',"id":'
        + json.dumps(sid)
        + ',"by":'
        + json.dumps(uid)
        + "}";
    add_change(b.id, b.seq, data);
    drop_shape(b.id, sid);
    send_all(b, data);
}

impl send_all(b: Board, data: str) {
    b.snap = None;
    if b.subs {
        chunk = sse_chunk(data);
        for c in b.subs {
            push(c, chunk);
        }
    }
}

impl new_id(b: Board) -> str {
    while True {
        sid = "s" + secrets.token_hex(8);
        if sid not in b.shapes {
            return sid;
        }
    }
}

impl create_shape(b: Board, uid: str, d: dict[str, any]) -> Outcome {
    given = opt_id(d);
    if given is not None {
        old = b.shapes.get(given);
        if old is not None {
            return Outcome(200, old.js);
        }
    }
    opid = opt_opid(d);
    s = read_shape(b, d, given if given is not None else new_id(b), {});
    b.shapes[s.id] = s;
    emit_shape(b, s, uid, opid);
    return Outcome(201, s.js);
}

impl bulk_create(b: Board, uid: str, items: any) -> Outcome {
    if not isinstance(items, list) or len(items) > 1000 {
        raise Bad("shapes must be a list of at most 1000 shapes");
    }
    fresh: list[Shape] = [];
    opids: list[str | None] = [];
    more: dict[str, bool] = {};
    for item in items {
        if not isinstance(item, dict) {
            raise Bad("each shape must be an object");
        }
        given = opt_id(item);
        if given is not None and (given in b.shapes or given in more) {
            continue;
        }
        sid = given if given is not None else new_id(b);
        while sid in more {
            sid = new_id(b);
        }
        s = read_shape(b, item, sid, more);
        more[sid] = s.kind == "frame";
        opids.append(opt_opid(item));
        fresh.append(s);
    }
    for (i, s) in enumerate(fresh) {
        b.shapes[s.id] = s;
        emit_shape(b, s, uid, opids[i]);
    }
    return Outcome(201, '{"created":' + str(len(fresh)) + "}");
}

impl patch_shape(b: Board, uid: str, sid: str, d: dict[str, any]) -> Outcome {
    s = b.shapes.get(sid);
    if s is None {
        return Outcome(404, '{"error":"no such shape"}');
    }
    kind: any = d.get("type");
    if kind is not None and kind != s.kind {
        raise Bad("a shape's type never changes");
    }
    x = opt_num(d, "x");
    y = opt_num(d, "y");
    w = opt_num(d, "w");
    h = opt_num(d, "h");
    text = opt_text(d);
    color = opt_color(d);
    frame = opt_frame(b, d, {}, sid);
    opid = opt_opid(d);
    if d.get("baseVersion") is not None {
        base = need_num(d, "baseVersion");
        if base != float(s.version) {
            return Outcome(409, '{"error":"conflict","shape":' + s.js + "}");
        }
    }
    dx = 0.0;
    dy = 0.0;
    if x is not None {
        dx = x - s.x;
        s.x = x;
    }
    if y is not None {
        dy = y - s.y;
        s.y = y;
    }
    if w is not None {
        s.w = w;
    }
    if h is not None {
        s.h = h;
    }
    if text is not None {
        s.text = text;
    }
    if color is not None {
        s.color = color;
    }
    if frame is not None {
        s.frame = frame;
    }
    s.version += 1;
    emit_shape(b, s, uid, opid);
    if s.kind == "frame" and (dx != 0.0 or dy != 0.0) {
        for k in b.shapes.values() {
            if k.frame == sid {
                k.x += dx;
                k.y += dy;
                k.version += 1;
                emit_shape(b, k, uid, opid);
            }
        }
    }
    return Outcome(200, s.js);
}

impl delete_shape(b: Board, uid: str, sid: str) -> Outcome {
    s = b.shapes.get(sid);
    if s is None {
        return Outcome(404, '{"error":"no such shape"}');
    }
    if s.kind == "frame" {
        for k in b.shapes.values() {
            if k.frame == sid {
                k.frame = "";
                k.version += 1;
                emit_shape(b, k, uid, None);
            }
        }
    }
    del b.shapes[sid];
    emit_delete(b, sid, uid);
    return Outcome(204, "");
}
