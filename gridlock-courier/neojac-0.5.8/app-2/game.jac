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
        home_dist: list[int] = [];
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
     ctx: any = None,
     last_tick: float = 0.0,
     score_hook: any = None,
     pending: any = None,
     signed_in: bool = False;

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

def block_color(kind: int) -> str;

def draw_car(x: float, y: float, angle: float, body: str, roof: str);

def draw;

def tick;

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
