import from js { JsNull, js_array, js_global, js_set_item }

glob CAM_BACK: float = 120.0,
     CAM_HEIGHT: float = 96.0,
     CAM_AHEAD: float = 42.0,
     CAM_TURN: float = 3.2,
     FOV: float = 0.96,
     FLOATS: int = 12,
     DRAW_DIST: float = 950.0,
     SHADOW_Y: float = 0.14,
     PROP_DIST: float = 520.0,
     LOD_DIST: float = 420.0,
     WHEEL_R: float = 3.1,
     VIEW_KINDS: list[str] = ["person", "car", "police", "helicopter", "player", "city"];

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
        ahead: float = 42.0,
        view: str = "",
        target: int = -1,
        side: int = 0;
}

glob gl: any = None,
     prog: any = None,
     water_prog: any = None,
     flat_prog: any = None,
     tex_prog: any = None,
     ground_prog: any = None,
     funi: dict[str, any] = {},
     tuni: dict[str, any] = {},
     guni: dict[str, any] = {},
     sky_prog: any = None,
     uni: dict[str, any] = {},
     wuni: dict[str, any] = {},
     suni: dict[str, any] = {},
     attr: dict[str, int] = {},
     wattr: dict[str, int] = {},
     sattr: dict[str, int] = {},
     mat_tex: list[any] = [],
     white_tex: any = None,
     shadow_tex: any = None,
     sky_tex: any = None,
     tex_count: int = 0,
     chunk_mesh: list[list[Mesh]] = [],
     outer_mesh: list[Mesh] = [],
     chunk_x: list[float] = [],
     chunk_z: list[float] = [],
     sky_mesh: Mesh = Mesh(),
     box_mesh: Mesh = Mesh(),
     disc_mesh: Mesh = Mesh(),
     arrow_mesh: Mesh = Mesh(),
     car_body: Mesh = Mesh(),
     car_top: Mesh = Mesh(),
     car_glass: Mesh = Mesh(),
     car_trim: Mesh = Mesh(),
     car_head: Mesh = Mesh(),
     car_tail: Mesh = Mesh(),
     wheel_l: Mesh = Mesh(),
     wheel_r: Mesh = Mesh(),
     police_trim: Mesh = Mesh(),
     bar_red: Mesh = Mesh(),
     bar_blue: Mesh = Mesh(),
     heli_body: Mesh = Mesh(),
     heli_glass: Mesh = Mesh(),
     bound_buf: any = None,
     ident: list[float] = [],
     view_aspect: float = 1.5,
     cull_k: float = 0.85,
     shadow_pass: bool = False,
     soft_gl: bool = False,
     tri_count: int = 0,
     st_tris: int = 0,
     st_anim: int = 0,
     st_spin: bool = False,
     st_rotors: int = 0,
     wheel_ang: dict[int, float] = {},
     prev_phase: list[float] = [],
     prev_clock: float = -1.0,
     prev_rotor: float = 0.0;

def init_gl(canvas: any) -> bool;
def shader(kind: any, src: str) -> any;
def link(vs: str, fs: str) -> any;
def locate(p: any, names: list[str], into: dict[str, any]);
def upload(data: list[float]) -> Mesh;
def make_tex(cv: any) -> any;
def build_city(g: Game);
def build_shapes;
def build_car;
def build_heli;
def build_sky;
def perspective(fovy: float, aspect: float, near: float, far: float) -> list[float];
def look_at(ex: float, ey: float, ez: float, cx: float, cy: float, cz: float) -> list[float];
def mul(a: list[float], b: list[float]) -> list[float];
def placed(
    x: float, y: float, z: float, ang: float, sx: float, sy: float, sz: float
) -> list[float];
def bind_mesh(m: Mesh, at: dict[str, int]);
def draw_static(m: Mesh);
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
def put(
    m: Mesh,
    x: float,
    z: float,
    ang: float,
    pivot: list[float],
    rot: float,
    off: list[float],
    size: list[float],
    col: list[float],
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
def draw_car(
    x: float,
    z: float,
    ang: float,
    body: list[float],
    police: bool,
    lights: int,
    spin: float,
    inside: bool,
    near: bool,
);
def draw_body(
    x: float,
    z: float,
    ang: float,
    phase: float,
    swing: float,
    shirt: list[float],
    pants: list[float],
    carrying: bool,
);
def draw_heli(x: float, z: float, ang: float, clock: float);
def draw_shop_icon(x: float, z: float, kind: str, clock: float);
def in_view(cam: Cam, x: float, z: float) -> bool;
def camera_distance(cam: Cam, g: Game) -> float;
def draw_marker(x: float, z: float, col: list[float], clock: float, is_pickup: bool);
def set_view(cam: Cam, g: Game, kind: str);
def view_spot(cam: Cam, g: Game, tx: float, tz: float, th: float, dist: float) -> list[float];
def view_camera(cam: Cam, g: Game);
def update_camera(cam: Cam, g: Game, dt: float, snap: bool);
def frame_uniforms(p: any, u: dict[str, any], cam: Cam, vp: list[float], clock: float);
def draw_actors(g: Game, cam: Cam, clock: float, show_car: bool);
def render(g: Game, cam: Cam, clock: float, show_car: bool);
def scene_stats(g: Game) -> any;
