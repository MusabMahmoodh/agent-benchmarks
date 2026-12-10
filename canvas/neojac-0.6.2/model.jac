import json;
import math;
import socket;
import time;

obj Bad(Exception) {}

obj User {
    has id: str,
        name: str,
        salt: bytes = b"",
        pwhash: bytes = b"";
}

obj Shape {
    has id: str,
        kind: str,
        x: float,
        y: float,
        w: float,
        h: float,
        text: str = "",
        color: str = "#ffd966",
        frame: str = "",
        version: int = 1,
        ord: int = 0,
        js: str = "",
        image: str = "";

    def render;

    def same(o: Shape) -> bool;
}

obj Comment {
    has id: str,
        shape: str,
        js: str;
}

obj Req {
    has method: str,
        path: str,
        query: str,
        headers: dict[str, str],
        body: bytes = b"";
}

obj Conn {
    has sock: socket.socket,
        fd: int,
        inbuf: bytearray = bytearray(),
        need: int = 0,
        head: int = 0,
        req: Req | None = None,
        out: list[bytes] = [],
        wr: bool = False,
        dirty: bool = False,
        closed: bool = False,
        close_after: bool = False,
        drain: int = 0,
        board: Board | None = None,
        uid: str = "",
        seen: float = 0.0,
        sent: float = 0.0;
}

obj Board {
    has id: str,
        name: str,
        owner: str,
        seq: int = 0,
        shapes: dict[str, Shape] = {},
        subs: list[Conn] = [],
        used: float = 0.0,
        snap: bytes | None = None,
        comments: list[Comment] = [];
}

glob dirty: list[Conn] = [];

def fnum(v: float) -> str;

def shape_from(d: any, ord: int, js: str) -> Shape;

def iso(t: float) -> str;

def push(c: Conn, data: bytes);

def sse_chunk(data: str) -> bytes;
