glob TILE: int = 32,
     COLS: int = 64,
     ROWS: int = 44,
     WIDTH: float = 960.0,
     HEIGHT: float = 640.0,
     WORLD_W: float = 2048.0,
     WORLD_H: float = 1408.0,
     T_BLOCK: int = 0,
     T_ROAD: int = 1,
     T_BRIDGE: int = 2,
     T_WATER: int = 3,
     POLICE_COUNT: int = 4,
     GOAL_MAX_DIST: float = 1100.0,
     FRAME_TURN: float = 0.16,
     ROUND_SECONDS: float = 120.0,
     START_LIVES: int = 3,
     MAX_DELIVERIES: int = 30,
     SPEED_LIMIT: float = 150.0,
     TOP_SPEED: float = 260.0,
     REVERSE_SPEED: float = 90.0,
     ACCEL: float = 135.0,
     ACCEL_FADE: float = 1.3,
     REVERSE_ACCEL: float = 100.0,
     BRAKE: float = 420.0,
     DRAG: float = 12.0,
     DRAG_K: float = 0.45,
     FRAME_SLOW: float = 0.3,
     TURN_EASY: float = 90.0,
     TURN_FAST: float = 0.55,
     BOUNCE_MIN: float = 50.0,
     BOUNCE: float = 0.35,
     REBOUND_RATE: float = 2400.0,
     STALL_SECONDS: float = 0.45,
     CRASH_DAMAGE: float = 40.0,
     TURN_RATE: float = 2.8,
     CAR_RADIUS: float = 9.0,
     POLICE_SPEED: float = 175.0,
     CATCH_RADIUS: float = 20.0,
     REACH_RADIUS: float = 22.0,
     GRACE_SECONDS: float = 1.5,
     STEER_RATE: float = 7.0,
     POLICE_ACCEL: float = 380.0,
     POLICE_TURN: float = 9.0,
     WALK_SPEED: float = 62.0,
     RUN_SPEED: float = 128.0,
     FOOT_ACCEL: float = 640.0,
     FOOT_TURN: float = 3.6,
     FOOT_RADIUS: float = 5.0,
     ENTER_RADIUS: float = 40.0,
     PARKED_COUNT: int = 16,
     TRAFFIC_COUNT: int = 10,
     TRAFFIC_SPEED: float = 95.0,
     TRAFFIC_ACCEL: float = 120.0,
     LANE: float = 11.0,
     PARK_OFFSET: float = 24.0,
     PEOPLE_COUNT: int = 16,
     SIDEWALK: float = 27.0,
     MAX_WANTED: int = 5,
     ARREST_SPEED: float = 30.0,
     STORE_RADIUS: float = 30.0,
     HELI_SPEED: float = 165.0,
     HELI_ACCEL: float = 220.0,
     HELI_SPAWN_DIST: float = 560.0,
     HELI_HEIGHT: float = 95.0,
     WANTED_POLICE_BOOST: float = 10.0,
     PURSUIT_SECONDS: float = 60.0,
     RESPONSE_SECONDS: float = 3.5,
     OFFICER_SPEED: float = 19.0,
     OFFICER_STOP: float = 58.0,
     OFFICER_REACH: float = 11.0,
     ARREST_WALK: float = 2.5,
     HIT_SPEED: float = 12.0,
     HIT_DAMAGE: float = 12.0,
     SHOT_RANGE: float = 200.0,
     SHOT_ARC: float = 0.2617,
     POLICE_HITS: int = 3,
     FLEE_SECONDS: float = 6.0,
     SHOT_FLASH: float = 0.12;

obj Rng {
    has state: int = 1;

    def next -> float;
    def below(n: int) -> int;
}

obj Point {
    has x: float = 0.0,
        y: float = 0.0;
}

obj Police {
    has x: float = 0.0,
        y: float = 0.0,
        home_x: float = 0.0,
        home_y: float = 0.0,
        angle: float = 0.0,
        speed: float = 0.0,
        parked: bool = False,
        hits: int = 0,
        disabled: bool = False;
}

obj Officer {
    has x: float = 0.0,
        y: float = 0.0,
        angle: float = 0.0,
        phase: float = 0.0,
        side: float = 1.0;
}

obj Car {
    has id: int = 0,
        x: float = 0.0,
        y: float = 0.0,
        angle: float = 0.0,
        speed: float = 0.0,
        color: list[float] = [],
        driving: bool = False,
        ci: int = 0,
        ri: int = 0,
        dc: int = 1,
        dr: int = 0,
        stuck: float = 0.0,
        ghost: float = 0.0,
        damage: float = 0.0,
        hit_cd: float = 0.0,
        push_x: float = 0.0,
        push_y: float = 0.0;
}

obj Person {
    has x: float = 0.0,
        y: float = 0.0,
        angle: float = 0.0,
        speed: float = 25.0,
        pace: float = 0.0,
        ci: int = 0,
        ri: int = 0,
        sx: int = 1,
        sy: int = 1,
        pci: int = 0,
        pri: int = 0,
        psx: int = 1,
        psy: int = 1,
        phase: float = 0.0,
        hit_cd: float = 0.0,
        push_x: float = 0.0,
        push_y: float = 0.0,
        flee: float = 0.0,
        shirt: list[float] = [],
        pants: list[float] = [];
}

obj Heli {
    has x: float = 0.0,
        y: float = 0.0,
        angle: float = 0.0,
        speed: float = 0.0,
        vx: float = 0.0,
        vy: float = 0.0,
        orbit: float = 0.0;
}

obj Store {
    has kind: str = "weapons",
        x: float = 0.0,
        y: float = 0.0,
        col: int = 0,
        row: int = 0;
}

obj Keys {
    has shift: bool = False,
        up: bool = False,
        down: bool = False,
        left: bool = False,
        right: bool = False;
}

obj Game {
    has seed: int = 1,
        road: list[bool] = [],
        tiles: list[int] = [],
        intersections: list[Point] = [],
        rng: Rng = Rng(),
        x: float = 0.0,
        y: float = 0.0,
        start_x: float = 0.0,
        start_y: float = 0.0,
        angle: float = 0.0,
        speed: float = 0.0,
        steer: float = 0.0,
        turn_left: float = 99.0,
        slow_left: float = 9999.0,
        rebound: bool = False,
        bounce: float = 0.0,
        stall: float = 0.0,
        score: int = 0,
        elapsed: float = 0.0,
        lives: int = 3,
        deliveries: int = 0,
        over: bool = False,
        running: bool = False,
        collisions: int = 0,
        touching: bool = False,
        last_hit: float = -10.0,
        pickup: Point | None = None,
        target: Point | None = None,
        picked_at: float = 0.0,
        police: list[Police] = [],
        chasing: bool = False,
        grace: float = 0.0,
        dist_map: list[int] = [],
        map_age: float = 99.0,
        last_points: int = 0,
        message: str = "",
        message_left: float = 0.0,
        ended: bool = False,
        grid_cols: list[int] = [],
        grid_rows: list[int] = [],
        cars: list[Car] = [],
        car_idx: int = 0,
        on_foot: bool = False,
        walk_phase: float = 0.0,
        car_rng: Rng = Rng(),
        people: list[Person] = [],
        people_rng: Rng = Rng(),
        wanted: int = 0,
        arrests: int = 0,
        helis: list[Heli] = [],
        heli_timer: float = 0.0,
        stores: list[Store] = [],
        station: Store = Store(kind="police"),
        weapon: str = "",
        pursuit_left: float = 0.0,
        pursuit_reason: str = "",
        was_speeding: bool = False,
        officers: list[Officer] = [],
        officer_time: float = 0.0,
        ammo: int = 0,
        shots: int = 0,
        hits: int = 0,
        shot_left: float = 0.0,
        shot_x: float = 0.0,
        shot_y: float = 0.0,
        shot_angle: float = 0.0,
        shot_len: float = 0.0;

    def build_city;
    def reset_round;
    def is_road(col: int, row: int) -> bool;
    def tile_at(col: int, row: int) -> int;
    def terrain(px: float, py: float) -> str;
    def teleport(px: float, py: float, heading: float);
    def blocked(px: float, py: float) -> bool;
    def overlap(px: float, py: float) -> float;
    def move_blocked(px: float, py: float, nx: float, ny: float) -> bool;
    def road_spot(far_from: Point | None, min_dist: float) -> Point;
    def place_pickup;
    def step(dt: float, keys: Keys);
    def drive(dt: float, keys: Keys);
    def move_police(dt: float);
    def build_map;
    def catch_player;
    def end_round;
    def time_left -> float;
    def radius -> float;
    def damage -> float;
    def wrecked -> bool;
    def slow(amount: float) -> float;
    def turn_factor -> float;
    def setup_cars;
    def lane_ok(x0: float, y0: float, x1: float, y1: float) -> bool;
    def free_spot(px: float, py: float, min_dist: float) -> bool;
    def lane_point(ci: int, ri: int, dc: int, dr: int) -> Point;
    def choose_turn(car: Car);
    def move_traffic(dt: float);
    def walk(dt: float, keys: Keys);
    def toggle_car -> bool;
    def near_car -> int;
    def pick_up;
    def carrying -> bool;
    def car_id -> int;
    def place_buildings(gen: Rng);
    def setup_people;
    def corner(ci: int, ri: int, sx: int, sy: int) -> Point;
    def next_corner(p: Person);
    def move_people(dt: float);
    def raise_wanted(level: int);
    def set_wanted(level: int);
    def arrest;
    def move_helis(dt: float);
    def near_store -> int;
    def steal_weapon(k: int) -> bool;
    def use_key -> bool;
    def offence(reason: str);
    def end_pursuit;
    def pursuit_active -> bool;
    def wreck_mode -> bool;
    def wreck_car;
    def hit_things(dt: float);
    def move_officers(dt: float);
    def store_weapon -> str;
    def can_fire -> bool;
    def fire -> bool;
    def shot_reach(tx: float, ty: float, rad: float) -> float;
    def prompt -> str;
}

def make_game(seed: int) -> Game;
