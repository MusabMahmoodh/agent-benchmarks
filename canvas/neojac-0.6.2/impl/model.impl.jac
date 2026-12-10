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
        + ',"version":'
        + str(self.version)
        + '}';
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
