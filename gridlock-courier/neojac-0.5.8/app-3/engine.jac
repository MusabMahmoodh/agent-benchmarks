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
        home: list[int];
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
        on_over: any = None;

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
    def flood(sc: int, sr: int) -> list[int];
    def move_cop(cop: Cop, field: list[int], sp: float, dt: float);
    def state -> dict[str, any];
    def attach(canvas: any);
    def draw_city;
    def draw;
    def draw_car(px: float, py: float, ang: float, body: str, roof: str);
    def draw_hud;
}

def tile_of(v: float) -> int;

def center(c: int) -> float;

def dist(ax: float, ay: float, qx: float, qy: float) -> float;

def lines(rng: Rng, count: int) -> list[int];
