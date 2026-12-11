import from js { JsNull, js_array, js_global, js_set_item }

glob CAM_BACK: float = 120.0,
     CAM_HEIGHT: float = 96.0,
     CAM_AHEAD: float = 42.0,
     CAM_TURN: float = 3.2,
     FOV: float = 0.96,
     FLOATS: int = 12,
     CHUNK: int = 8,
     WATER_Y: float = 4.0,
     DRAW_DIST: float = 950.0;

obj Mesh {
    has buf: any = None,
        count: int = 0;
}

obj Cam {
    has x: float = 0.0,
        y: float = 0.0,
        z: float = 0.0,
        heading: float = 0.0,
        lx: float = 0.0,
        ly: float = 0.0,
        lz: float = 0.0,
        mode: str = "chase",
        back: float = 120.0,
        height: float = 96.0,
        ahead: float = 42.0;
}

glob gl: any = None,
     float_array: any = None,
     prog: any = None,
     hud_prog: any = None,
     uni: dict[str, any] = {},
     hud_uni: dict[str, any] = {},
     attr: dict[str, int] = {},
     hud_attr: int = 0,
     wall_tex: any = None,
     hud_tex: any = None,
     hud_quad: any = None,
     city_mesh: Mesh = Mesh(),
     city_chunks: list[Mesh] = [],
     chunk_x: list[float] = [],
     chunk_z: list[float] = [],
     box_mesh: Mesh = Mesh(),
     disc_mesh: Mesh = Mesh(),
     arrow_mesh: Mesh = Mesh(),
     vp: list[float] = [],
     bound_buf: any = None,
     ident: list[float] = [];

def init_gl(canvas: any) -> bool;
def shader(kind: any, src: str) -> any;
def link(vs: str, fs: str) -> any;
def upload(data: list[float]) -> Mesh;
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
    tex: bool,
);
def tile_hash(col: int, row: int, seed: int, k: int) -> int;
def build_city(g: Game);
def build_shapes;
def make_wall_texture -> any;
def perspective(fovy: float, aspect: float, near: float, far: float) -> list[float];
def look_at(ex: float, ey: float, ez: float, cx: float, cy: float, cz: float) -> list[float];
def mul(a: list[float], b: list[float]) -> list[float];
def placed(
    x: float, y: float, z: float, ang: float, sx: float, sy: float, sz: float
) -> list[float];
def draw_mesh(
    m: Mesh,
    model: list[float],
    sx: float,
    sy: float,
    sz: float,
    tint: list[float],
    emit: list[float],
    alpha: float,
);
def part(
    x: float,
    z: float,
    ang: float,
    ox: float,
    oy: float,
    oz: float,
    sx: float,
    sy: float,
    sz: float,
    col: list[float],
    emit: list[float],
    alpha: float,
);
def draw_car(x: float, z: float, ang: float, body: list[float], police: bool, lights: int);
def draw_person(x: float, z: float, ang: float, phase: float, moving: bool, carrying: bool);
def draw_walker(
    x: float, z: float, ang: float, phase: float, shirt: list[float], pants: list[float]
);
def draw_heli(x: float, z: float, ang: float, clock: float);
def draw_shop_icon(x: float, z: float, kind: str, clock: float);
def draw_hood(x: float, z: float, ang: float, body: list[float]);
def in_view(cam: Cam, x: float, z: float) -> bool;
def camera_distance(cam: Cam, g: Game) -> float;
def draw_marker(x: float, z: float, col: list[float], clock: float, is_pickup: bool);
def draw_shadow(x: float, z: float, ang: float);
def update_camera(cam: Cam, g: Game, dt: float, snap: bool);
def render(
    g: Game, cam: Cam, clock: float, hud: any, hud_dirty: bool, hud_frac: float, show_car: bool
);
