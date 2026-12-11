import from js { JsNull, js_array }

glob TILE: int = 32,
     COLS: int = 64,
     ROWS: int = 44,
     WIDTH: float = 2048.0,
     HEIGHT: float = 1408.0,
     VIEW_W: float = 960.0,
     VIEW_H: float = 640.0,
     WATER: int = 3,
     DECK_R: float = 1.0,
     MINI_SCALE: float = 0.125,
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
     POLICE_COUNT: int = 5,
     CATCH_DIST: float = 18.0,
     REACH_DIST: float = 20.0,
     STEP: float = 0.016,
     FOOT_R: float = 4.0,
     WALK_SPEED: float = 55.0,
     RUN_SPEED: float = 125.0,
     FOOT_ACCEL: float = 650.0,
     FOOT_TURN: float = 3.4,
     ENTER_DIST: float = 40.0,
     PARKED_COUNT: int = 16,
     TRAFFIC_COUNT: int = 12,
     PEOPLE_COUNT: int = 14,
     STORE_DIST: float = 30.0,
     ARREST_SPEED: float = 25.0,
     MAX_WANTED: int = 5,
     HELI_SPEED: float = 190.0,
     HELI_ALT: float = 72.0,
     CALM_SECONDS: float = 20.0,
     CALM_DIST: float = 420.0,
     WEAPONS: list[str] = ["pistol", "shotgun", "smg"];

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

obj Car {
    has id: int = 0,
        x: float = 0.0,
        y: float = 0.0,
        angle: float = 0.0,
        speed: float = 0.0,
        traffic: bool = False,
        driver: int = 0,
        color: int = 0,
        tx: float = 0.0,
        ty: float = 0.0,
        from_tile: int = -1,
        cruise: float = 80.0,
        stolen: bool = False;
}

obj Person {
    has x: float = 0.0,
        y: float = 0.0,
        tx: float = 0.0,
        ty: float = 0.0,
        from_tile: int = -1,
        angle: float = 0.0,
        pace: float = 32.0,
        phase: float = 0.0,
        shirt: int = 0,
        panic: float = 0.0;
}

obj Heli {
    has x: float = 0.0,
        y: float = 0.0,
        alt: float = 160.0,
        angle: float = 0.0,
        orbit: float = 0.0;
}

obj Store {
    has kind: str = "weapons",
        x: float = 0.0,
        y: float = 0.0,
        fx: float = 0.0,
        fy: float = 0.0,
        side: float = 1.0;
}

obj World {
    has seed: int = 1,
        rng: Rng = Rng(),
        grid: list[int] = [],
        shade: list[int] = [],
        road_tiles: list[int] = [],
        bridge: list[bool] = [],
        car_dist: list[int] = [],
        car_dist_tile: int = -1,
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
        grace_until: float = 0.0,
        cars: list[Car] = [],
        car_id: int = 0,
        on_foot: bool = False,
        walk_phase: float = 0.0,
        traffic_rng: Rng = Rng(),
        people: list[Person] = [],
        people_rng: Rng = Rng(),
        wanted: int = 0,
        arrests: int = 0,
        calm: float = 0.0,
        helis: list[Heli] = [],
        heli_cool: float = 0.0,
        stores: list[Store] = [],
        station: Store = Store(kind="police"),
        weapon: str = "",
        weapons_taken: int = 0;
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
     CHUNK_COLS: int = 13,
     CHUNK_ROWS: int = 9,
     CHUNK_R: float = 115.0,
     cube_mesh: Mesh = Mesh(),
     disc_mesh: Mesh = Mesh(),
     ring_mesh: Mesh = Mesh(),
     world_gen: int = 0,
     built_gen: int = -1,
     built_seed: int = -1,
     built_mini_seed: int = -1,
     mini_canvas: any = None,
     mini_ctx: any = None,
     mini_bg: any = None,
     cam_x: float = 0.0,
     cam_y: float = 0.0,
     cam_z: float = 0.0,
     cam_yaw: float = 0.0,
     cam_ready: bool = False,
     cam_mode: str = "chase",
     cam_lx: float = 0.0,
     cam_ly: float = 0.0,
     cam_lz: float = 0.0,
     cam_back: float = 100.0,
     cam_up: float = 88.0,
     cam_ahead: float = 46.0,
     CAR_COLORS: list[list[float]] = [
         [0.9, 0.22, 0.27],
         [0.2, 0.55, 0.85],
         [0.95, 0.75, 0.2],
         [0.3, 0.7, 0.35],
         [0.85, 0.85, 0.88],
         [0.55, 0.3, 0.7],
         [0.95, 0.5, 0.15],
         [0.25, 0.27, 0.3],
         [0.1, 0.65, 0.65]
     ],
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

def axis_layout(rng: Rng, n: int, choices: list[int], river_w: int) -> list[int];

def add_rivers(w: World, cols: list[int], rows: list[int]);

def terrain_at(x: float, y: float) -> str;

def near_bridge(c: int, r: int) -> bool;

def spot_tile(rng: Rng, origin: Spot, min_px: float, max_px: float) -> int;

def teleport(x: any, y: any, heading: any);

def minimap_markers -> any;

def attach_minimap(canvas: any);

def paint_minimap_bg;

def draw_minimap;

def build_city(w: World);

def tile_center(i: int) -> Spot;

def tile_of(x: float, y: float) -> int;

def solid_at(c: int, r: int) -> bool;

def blocked(x: float, y: float) -> bool;

def blocked_r(x: float, y: float, size: float) -> bool;

def place_cars(w: World);

def player_car -> Car | None;

def sync_player_car;

def nearest_free_car -> Car | None;

def toggle_car;

def toggle_camera;

def step_foot(dt: float);

def move_traffic(car: Car, dt: float);

def debug_pickup;

def pick_up;

def draw_person(x: float, y: float, angle: float, phase: float, carrying: bool);

def draw_package_on(x: float, y: float, angle: float, height: float);

def car_js(c: Car) -> any;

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

def step_car(dt: float);

def step_rest(dt: float);

def camera_distance -> float;

def is_block(c: int, r: int) -> bool;

def rgb_css(c: list[float]) -> str;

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

def draw_car(x: float, y: float, angle: float, body: list[float], interior: bool);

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

def key_name(raw: any) -> str;

def key_action(name: str);

def typing_in(e: any) -> bool;

def on_key_down(e: any);

def on_key_up(e: any);

def set_signed_in(flag: bool);

def set_score_hook(hook: any);

def attach_canvas(canvas: any);

def install_game;

def place_extras(w: World);

def door_candidates(w: World) -> list[Store];

def place_person(w: World, p: Person, t: int);

def person_next(p: Person);

def step_people(dt: float);

def set_wanted(n: int);

def raise_wanted(n: int);

def update_wanted(dt: float);

def step_helis(dt: float);

def nearest_store -> Store | None;

def steal_weapon(s: Store);

def arrest_player;

def police_catch;

def draw_walker(x: float, y: float, angle: float, phase: float, shirt: list[float], trousers: list[float]);

def draw_heli(h: Heli, blink: bool);

def draw_store(s: Store, blink: bool);

def paint_wanted(hc: any);
