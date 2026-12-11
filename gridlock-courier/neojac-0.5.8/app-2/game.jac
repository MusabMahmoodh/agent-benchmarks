import from js { JsNull, js_array }

glob TILE: int = 32,
     COLS: int = 30,
     ROWS: int = 20,
     WIDTH: float = 960.0,
     HEIGHT: float = 640.0,
     ROUND_SECONDS: float = 120.0,
     START_LIVES: int = 3,
     MAX_DELIVERIES: int = 30,
     MAX_SPEED: float = 250.0,
     REVERSE_MAX: float = 80.0,
     SPEED_LIMIT: float = 150.0,
     ACCEL: float = 170.0,
     BRAKE: float = 340.0,
     DRAG: float = 70.0,
     TURN_RATE: float = 3.0,
     CAR_R: float = 9.0,
     POLICE_SPEED: float = 160.0,
     POLICE_COUNT: int = 3,
     CATCH_DIST: float = 18.0,
     REACH_DIST: float = 20.0,
     STEP: float = 0.016;

obj Rng {
    has s: int = 1;

    def next -> float;

    def below(n: int) -> int;
}

obj Spot {
    has x: float = 0.0,
        y: float = 0.0;
}

obj Cop {
    has x: float = 0.0,
        y: float = 0.0,
        home_x: float = 0.0,
        home_y: float = 0.0,
        tx: float = 0.0,
        ty: float = 0.0,
        home_dist: list[int] = [],
        heading: float = 0.0;
}

obj World {
    has seed: int = 1,
        rng: Rng = Rng(),
        grid: list[int] = [],
        shade: list[int] = [],
        road_tiles: list[int] = [],
        car_x: float = 32.0,
        car_y: float = 32.0,
        angle: float = 0.0,
        steer: float = 0.0,
        speed: float = 0.0,
        score: int = 0,
        lives: int = 3,
        deliveries: int = 0,
        collisions: int = 0,
        touching: bool = False,
        elapsed: float = 0.0,
        running: bool = False,
        over: bool = False,
        started: bool = False,
        carrying: bool = False,
        picked_at: float = 0.0,
        pickup: Spot = Spot(),
        target: Spot = Spot(),
        cops: list[Cop] = [],
        chasing: bool = False,
        flash: float = 0.0,
        message: str = "",
        message_until: float = 0.0,
        last_sent: int = -1,
        grace_until: float = 0.0;
}

glob world: World = World(),
     base_seed: int = 0,
     pick_rng: Rng = Rng(),
     held: dict[str, bool] = {},
     pressed: dict[str, int] = {},

     last_tick: float = 0.0,
     last_frame: float = 0.0,
     MAX_FRAME_DT: float = 0.05,
     STEER_RATE: float = 7.0,
     last_draw: float = -1000.0,
     score_hook: any = None,
     pending: any = None,
     signed_in: bool = False;

obj Mesh {
    has buf: any = None,
        count: int = 0;
}

glob gl: any = None,
     scene_prog: any = None,
     hud_prog: any = None,
     hud_tex: any = None,
     hud_quad: any = None,
     hud_canvas: any = None,
     hud_ctx: any = None,
     hud_key: str = "",
     panel_canvas: any = None,
     panel_ctx: any = None,
     panel_tex: any = None,
     panel_key: str = "",
     panel_rect: list[float] = [],
     uni: dict[str, any] = {},
     city_meshes: list[Mesh] = [],
     CHUNK: int = 5,
     CHUNK_COLS: int = 6,
     CHUNK_ROWS: int = 4,
     CHUNK_R: float = 115.0,
     cube_mesh: Mesh = Mesh(),
     disc_mesh: Mesh = Mesh(),
     ring_mesh: Mesh = Mesh(),
     world_gen: int = 0,
     built_gen: int = -1,
     cam_x: float = 0.0,
     cam_y: float = 0.0,
     cam_z: float = 0.0,
     cam_yaw: float = 0.0,
     cam_ready: bool = False,
     CAM_BACK: float = 100.0,
     CAM_UP: float = 88.0,
     CAM_AHEAD: float = 46.0,
     FOG_RGB: list[float] = [0.62, 0.72, 0.84];

glob audio_ctx: any = None,
     audio_master: any = None,
     engine_osc: any = None,
     engine_sub: any = None,
     engine_filter: any = None,
     engine_gain: any = None,
     siren_osc: any = None,
     siren_lfo: any = None,
     siren_gain: any = None,
     engine_on: bool = False,
     siren_on: bool = False;

def start_audio;

def update_audio;

def mix_seed(n: int) -> int;

def read_seed -> int | None;

def axis_roads(rng: Rng, n: int, choices: list[int]) -> list[bool];

def build_city(w: World);

def tile_center(i: int) -> Spot;

def tile_of(x: float, y: float) -> int;

def solid_at(c: int, r: int) -> bool;

def blocked(x: float, y: float) -> bool;

def distances_from(start: int) -> list[int];

def far_road_tile(rng: Rng, avoid: list[Spot], min_px: float) -> int;

def cop_home_tile(rng: Rng, avoid: list[Spot]) -> int;

def new_world(seed: int) -> World;

def reset_cops;

def show_message(text: str, seconds: float);

def start_round;

async def send_score(points: any) -> int;

def end_round;

def catch_player;

def key_down(name: str) -> bool;

def move_cop(cop: Cop, dist: list[int], chase_car: bool, dt: float);

def step(dt: float);

def time_left -> float;

def block_rgb(kind: int) -> list[float];

def hex_rgb(text: str) -> list[float];

def add_face(out: list[float], p: list[float], n: list[float], col: list[float], mat: float);

def add_box(
    out: list[float],
    x0: float,
    y0: float,
    z0: float,
    x1: float,
    y1: float,
    z1: float,
    side: list[float],
    top: list[float],
    mat: float
);

def build_city_mesh(w: World) -> list[list[float]];

def unit_cube_data -> list[float];

def ring_data(inner: float, segs: int) -> list[float];

def upload_mesh(data: list[float]) -> Mesh;

def compile_program(vs: str, fs: str, names: list[str]) -> any;

def init_gl(canvas: any) -> bool;

def mat_mul(a: list[float], b: list[float]) -> list[float];

def perspective(fovy: float, aspect: float, near: float, far: float) -> list[float];

def look_at(ex: float, ey: float, ez: float, tx: float, ty: float, tz: float) -> list[float];

def part_matrix(
    px: float,
    pz: float,
    theta: float,
    lx: float,
    ly: float,
    lz: float,
    sx: float,
    sy: float,
    sz: float
) -> list[float];

def to_f32(data: list[float]) -> any;

def draw_mesh(
    m: Mesh,
    model: list[float],
    scale: list[float],
    tint: list[float],
    mat_add: float,
    alpha: float
);

def draw_part(
    m: Mesh,
    px: float,
    pz: float,
    theta: float,
    lx: float,
    ly: float,
    lz: float,
    sx: float,
    sy: float,
    sz: float,
    tint: list[float],
    mat_add: float,
    alpha: float
);

def draw_vehicle(x: float, y: float, angle: float, police: bool, siren: bool, blink: bool);

def update_camera(dt: float, snap: bool);

def make_hud_tex -> any;

def paint_hud;

def draw_hud_layer;

def draw;

def tick;

def frame(ts: any);

def watchdog;

def point_js(s: Spot | None) -> any;

def game_state -> any;

def press_key(key: any, ms: any) -> any;

def is_arrow(name: str) -> bool;

def typing_in(e: any) -> bool;

def on_key_down(e: any);

def on_key_up(e: any);

def set_signed_in(flag: bool);

def set_score_hook(hook: any);

def attach_canvas(canvas: any);

def install_game;
