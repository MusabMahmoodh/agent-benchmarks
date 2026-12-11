def tile_hash(col: int, row: int, seed: int, k: int) -> int;
def vert(
    v: list[float],
    x: float,
    y: float,
    z: float,
    n: list[float],
    c: list[float],
    u: float,
    w: float,
    t: float,
);
def quad(
    v: list[float],
    p: list[list[float]],
    n: list[float],
    c: list[float],
    uv: list[list[float]],
    t: float,
);
def face_normal(p0: list[float], p1: list[float], p2: list[float]) -> list[float];
def face(v: list[float], p: list[list[float]], c: list[float], uv: list[list[float]], t: float);
def tri(v: list[float], p: list[list[float]], c: list[float], t: float);
def flat_quad(
    v: list[float],
    x0: float,
    z0: float,
    x1: float,
    z1: float,
    y: float,
    c: list[float],
    scale: float,
    t: float,
);
def add_box(
    v: list[float],
    x0: float,
    y0: float,
    z0: float,
    x1: float,
    y1: float,
    z1: float,
    side: list[float],
    top: list[float],
    t: float,
);
def frustum(
    v: list[float],
    a: list[float],
    y0: float,
    b: list[float],
    y1: float,
    side: list[float],
    top: list[float],
    t: float,
);
def prism(
    v: list[float],
    cx: float,
    cz: float,
    r0: float,
    r1: float,
    y0: float,
    y1: float,
    n: int,
    side: list[float],
    top: list[float],
    t: float,
);
def blob(
    v: list[float],
    cx: float,
    cy: float,
    cz: float,
    rx: float,
    ry: float,
    lo: list[float],
    hi: list[float],
    segs: int,
    t: float,
);
def wall(
    v: list[float],
    x0: float,
    z0: float,
    x1: float,
    z1: float,
    y0: float,
    y1: float,
    c: list[float],
    u1: float,
    v0: float,
    v1: float,
);
def wall_ring(
    v: list[float],
    x0: float,
    z0: float,
    x1: float,
    z1: float,
    y0: float,
    y1: float,
    c: list[float],
    bay: float,
    floor: float,
);
def round_wall(
    v: list[float],
    cx: float,
    cz: float,
    r: float,
    y0: float,
    y1: float,
    n: int,
    c: list[float],
    bay: float,
    floor: float,
);
def face_dir(v: list[float], p: list[list[float]], c: list[float], t: float, d: list[float]);
def tri_dir(v: list[float], p: list[list[float]], c: list[float], t: float, d: list[float]);
def vquad(
    v: list[float],
    cx: float,
    cz: float,
    nx: float,
    nz: float,
    hw: float,
    y0: float,
    y1: float,
    c: list[float],
    uv: list[float],
    t: float,
);
def hexa(v: list[float], a: list[list[float]], b: list[list[float]], c: list[float], t: float);
def column(
    v: list[float], x: float, z: float, hw: float, y0: float, y1: float, c: list[float], t: float
);
