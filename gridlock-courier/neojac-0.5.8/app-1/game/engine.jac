glob TILE: int = 32,
     COLS: int = 30,
     ROWS: int = 20,
     WIDTH: float = 960.0,
     HEIGHT: float = 640.0,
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
     POLICE_TURN: float = 9.0;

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

obj Keys {
    has up: bool = False,
        down: bool = False,
        left: bool = False,
        right: bool = False;
}

obj Game {
    has seed: int = 1,
        road: list[bool] = [],
        intersections: list[Point] = [],
        rng: Rng = Rng(),
        x: float = 0.0,
        y: float = 0.0,
        start_x: float = 0.0,
        start_y: float = 0.0,
        angle: float = 0.0,
        speed: float = 0.0,
        steer: float = 0.0,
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
        ended: bool = False;

    def build_city;
    def reset_round;
    def is_road(col: int, row: int) -> bool;
    def blocked(px: float, py: float) -> bool;
    def road_spot(far_from: Point | None, min_dist: float) -> Point;
    def place_pickup;
    def step(dt: float, keys: Keys);
    def drive(dt: float, keys: Keys);
    def move_police(dt: float);
    def build_map;
    def catch_player;
    def end_round;
    def time_left -> float;
}

def make_game(seed: int) -> Game;
