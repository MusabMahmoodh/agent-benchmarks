import from js { JsNull, js_promise }

glob TILE: float = 32.0,
     COLS: int = 30,
     ROWS: int = 20,
     W: float = 960.0,
     H: float = 640.0,
     ROUND_SECONDS: float = 120.0,
     START_LIVES: int = 3,
     MAX_DELIVERIES: int = 30,
     STEP: float = 1.0 / 120.0,
     MAX_FWD: float = 240.0,
     MAX_REV: float = 90.0,
     ACCEL: float = 230.0,
     BRAKE: float = 430.0,
     DRAG: float = 120.0,
     TURN: float = 2.8,
     LIMIT: float = 150.0,
     CAR_R: float = 10.0,
     GRAB_R: float = 22.0,
     CATCH_R: float = 20.0,
     POLICE_SPEED: float = 185.0,
     POLICE_HOME_SPEED: float = 110.0,
     GRACE: float = 2.0,
     PI: float = 3.141592653589793;

obj Rng {
    has s: int = 1;

    def next -> float;

    def upto(n: int) -> int;
}

obj Spot {
    has x: float,
        y: float;
}

obj Cop {
    has x: float,
        y: float,
        hx: float,
        hy: float,
        tx: float,
        ty: float,
        home: list[int],
        ang: float = 0.0;
}

obj Game {
    has seed: int = 1,
        norm: int = 1,
        grid: list[int] = [],
        shade: list[int] = [],
        road_cols: list[int] = [],
        road_rows: list[int] = [],
        start_x: float = 0.0,
        start_y: float = 0.0,
        x: float = 0.0,
        y: float = 0.0,
        angle: float = 0.0,
        speed: float = 0.0,
        score: int = 0,
        t: float = 0.0,
        lives: int = 3,
        deliveries: int = 0,
        collisions: int = 0,
        touching: bool = False,
        running: bool = False,
        over: bool = False,
        started: bool = False,
        pickup: Spot | None = None,
        target: Spot | None = None,
        picked_at: float = 0.0,
        cops: list[Cop] = [],
        cop_starts: list[Spot] = [],
        chase_field: list[int] = [],
        field_age: float = 99.0,
        grace: float = 0.0,
        flash: float = 0.0,
        flash_text: str = "",
        last_gain: int = 0,
        rng: Rng = Rng(),
        spots_rng: Rng = Rng(),
        keys: dict[str, bool] = {},
        held: dict[str, int] = {},
        last_ms: float = -1.0,
        acc: float = 0.0,
        canvas: any = None,
        ctx: any = None,
        city: any = None,
        on_over: any = None,
        scene: Scene | None = None,
        hud: any = None,
        cam_yaw: float = 0.0,
        cam_x: float = 0.0,
        cam_y: float = 0.0,
        hud_sig: str = "",
        last_draw: float = -1000.0,
        chasing: bool = False,
        audio: Sound = Sound();

    def setup(seed: int);
    def build_city;
    def is_road(c: int, r: int) -> bool;
    def blocked(px: float, py: float) -> bool;
    def road_spots -> list[Spot];
    def pick_spot(away: list[Spot], gap: float) -> Spot;
    def reset_round;
    def start;
    def finish;
    def end_round;
    def catch_car;
    def key_down(k: str) -> bool;
    def advance(now: float);
    def step(dt: float);
    def step_car(dt: float);
    def step_goals;
    def step_police(dt: float);
    def turn_cops(dt: float);
    def flood(sc: int, sr: int) -> list[int];
    def move_cop(cop: Cop, field: list[int], sp: float, dt: float);
    def state -> dict[str, any];
    def attach(canvas: any);
    def draw_city;
    def draw;
    def draw_hud;
    def draw_minimap(g: any);
    def hud_key -> str;
    def follow_camera(dt: float);
    def camera_pos -> list[float];
    def draw_scene;
    def draw_car3d(px: float, py: float, ang: float, body: list[float], roof: list[float], cop: bool, lit: bool);
    def build_city_mesh(towers: bool) -> list[float];
    def unlock_sound;
    def update_sound;
}

obj Sound {
    has ctx: any = None,
        ready: bool = False,
        failed: bool = False,
        master: any = None,
        eng_gain: any = None,
        eng_osc: any = None,
        eng_sub: any = None,
        eng_filter: any = None,
        sir_gain: any = None,
        sir_osc: any = None,
        sir_lfo: any = None,
        engine_on: bool = False,
        siren_on: bool = False;

    def unlock;
    def build;
    def set_engine(on: bool, speed: float);
    def set_siren(on: bool);
}

obj Scene {
    has gl: any = None,
        plain: dict[str, any] = {},
        walls: dict[str, any] = {},
        hudp: dict[str, any] = {},
        u: dict[str, any] = {},
        city: any = None,
        city_n: int = 0,
        towers: any = None,
        towers_n: int = 0,
        cube: any = None,
        cube_n: int = 0,
        cyl: any = None,
        cyl_n: int = 0,
        ring: any = None,
        ring_n: int = 0,
        arrow: any = None,
        arrow_n: int = 0,
        dyns: list[any] = [],
        dyn_at: int = 0,
        t_cube: list[float] = [],
        t_cyl: list[float] = [],
        t_ring: list[float] = [],
        t_arrow: list[float] = [],
        batch: list[float] = [],
        hud_tex: any = None;

    def open(canvas: any) -> bool;
    def compile(vs: str, fs: str) -> dict[str, any];
    def upload(data: list[float]) -> any;
    def use_mesh(buf: any);
    def use_prog(u: dict[str, any]);
    def begin(vp: list[float], ex: float, ey: float, ez: float, fx: float, fz: float);
    def draw_mesh(buf: any, n: int, m: list[float], col: list[float], emit: float, alpha: float);
    def box(cx: float, cy: float, cz: float, c: float, s: float, sx: float, sy: float, sz: float, col: list[float], emit: float);
    def draw_hud(src: any, fresh: bool, rects: list[list[float]]);
    def add(tpl: list[float], m: list[float], col: list[float], emit: float, out: list[float]);
    def flush(data: list[float]);
    def next_buf -> any;
}

def mat_mul(a: list[float], b: list[float]) -> list[float];

def perspective(fovy: float, aspect: float, near: float, far: float) -> list[float];

def look_at(ex: float, ey: float, ez: float, tx: float, ty: float, tz: float) -> list[float];

def model(cx: float, cy: float, cz: float, c: float, s: float, sx: float, sy: float, sz: float) -> list[float];

def push_box(out: list[float], x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, side: list[float], top: list[float], kind: float, top_kind: float);

def push_quad(out: list[float], x0: float, z0: float, x1: float, z1: float, y: float, col: list[float], kind: float);

def push_vert(out: list[float], x: float, y: float, z: float, nx: float, ny: float, nz: float, col: list[float], kind: float);

def cylinder_mesh(seg: int, inner: float) -> list[float];

def arrow_mesh -> list[float];

def tile_of(v: float) -> int;

def center(c: int) -> float;

def dist(ax: float, ay: float, qx: float, qy: float) -> float;

def lines(rng: Rng, count: int) -> list[int];
