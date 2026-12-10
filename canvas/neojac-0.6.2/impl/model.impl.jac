impl Shape.render {
    fr = json.dumps(self.frame) if self.frame else "null";
    self.js = '{"id":'
        + json.dumps(self.id)
        + ',"type":"'
        + self.kind
        + '","x":'
        + fnum(self.x)
        + ',"y":'
        + fnum(self.y)
        + ',"w":'
        + fnum(self.w)
        + ',"h":'
        + fnum(self.h)
        + ',"text":'
        + json.dumps(self.text)
        + ',"color":"'
        + self.color
        + '","frameId":'
        + fr
        + ((',"imageId":' + json.dumps(self.image)) if self.kind == "image" else "")
        + ',"version":'
        + str(self.version)
        + '}';
}

impl Shape.same(o: Shape) -> bool {
    return self.kind == o.kind
        and self.x == o.x
        and self.y == o.y
        and self.w == o.w
        and self.h == o.h
        and self.text == o.text
        and self.color == o.color
        and self.frame == o.frame
        and self.image == o.image;
}

impl shape_from(d: any, ord: int, js: str) -> Shape {
    fr: any = d["frameId"];
    im: any = d.get("imageId");
    return Shape(
        id=d["id"],
        kind=d["type"],
        x=float(d["x"]),
        y=float(d["y"]),
        w=float(d["w"]),
        h=float(d["h"]),
        text=d["text"],
        color=d["color"],
        frame=fr if isinstance(fr, str) else "",
        version=int(d["version"]),
        ord=ord,
        js=js,
        image=im if isinstance(im, str) else "",
    );
}

impl iso(t: float) -> str {
    whole = int(math.floor(t));
    ms = int((t - float(whole)) * 1000.0);
    if ms > 999 {
        ms = 999;
    }
    tail = str(ms);
    while len(tail) < 3 {
        tail = "0" + tail;
    }
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(whole)) + "." + tail + "Z";
}

impl fnum(v: float) -> str {
    if abs(v) < 1e15 and v == math.floor(v) {
        return str(int(v));
    }
    return repr(v);
}

impl push(c: Conn, data: bytes) {
    if c.closed {
        return;
    }
    c.out.append(data);
    if not c.dirty {
        c.dirty = True;
        dirty.append(c);
    }
}

impl sse_chunk(data: str) -> bytes {
    body = ("data: " + data + "\n\n").encode("utf-8");
    return (hex(len(body))[2:] + "\r\n").encode("ascii") + body + b"\r\n";
}
