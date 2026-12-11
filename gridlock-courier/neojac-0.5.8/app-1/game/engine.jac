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
     ACCEL: float = 170.0,
     BRAKE: float = 420.0,
     DRAG: float = 90.0,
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
     WANTED_POLICE_BOOST: float = 10.0;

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
        speed: float = 0.0;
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
        ghost: float = 0.0;
}

obj Person {
    has x: float = 0.0,
        y: float = 0.0,
        angle: float = 0.0,
        speed: float = 25.0,
        ci: int = 0,
        ri: int = 0,
        sx: int = 1,
        sy: int = 1,
        pci: int = 0,
        pri: int = 0,
        psx: int = 1,
        psy: int = 1,
        phase: float = 0.0,
        shirt: list[float] = [],
        pants: list[float] = [];
}

obj Heli {
    has x: float = 0.0,
        y: float = 0.0,
        angle: float = 0.0,
        speed: float = 0.0,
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
        weapon: str = "";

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
}

def make_game(seed: int) -> Game;
