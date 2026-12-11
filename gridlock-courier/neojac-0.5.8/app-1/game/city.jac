import from js { js_global }

glob M_FLAT: int = 0,
     M_ASPHALT: int = 1,
     M_PAVE: int = 2,
     M_GRASS: int = 3,
     M_OFFICE: int = 4,
     M_BRICK: int = 5,
     M_STUCCO: int = 6,
     M_SHOP: int = 7,
     M_ROOF: int = 8,
     M_SIGN: int = 9,
     M_WATER: int = 10,
     M_PROP: int = 11,
     M_ROAD: int = 12,
     M_ROADX: int = 13,
     N_MAT: int = 14,
     CHUNK: int = 8,
     WATER_Y: float = 4.0,
     CURB: float = 1.2,
     SHADOW_CELL: float = 2.0,
     SUN: list[float] = [0.5413, 0.7677, 0.3445],
     UP: list[float] = [0.0, 1.0, 0.0];

obj City {
    has parts: list[list[list[float]]] = [],
        cx: list[float] = [],
        cz: list[float] = [],
        outer: list[list[float]] = [],
        shadow: any = None,
        sw: int = 0,
        sh: int = 0;
}

glob tops: any = None,
     field: any = None,
     tw: int = 0,
     th: int = 0,
     cseed: int = 1,
     cgrid_cols: list[int] = [],
     cgrid_rows: list[int] = [];

def occ_box(x0: float, z0: float, x1: float, z1: float, top: float);
def occ_disc(cx: float, cz: float, r: float, top: float);
def sweep_shadow -> any;
def lit_at(x: float, y: float, z: float) -> float;
def bake(data: list[float]);
def new_parts -> list[list[float]];
def blockish(g: Game, col: int, row: int) -> bool;
def cornice(
    v: list[float], x0: float, z0: float, x1: float, z1: float, y: float, h: float, c: list[float]
);
def tree(b: list[list[float]], x: float, z: float, y: float, k: int);
def lamp(v: list[float], x: float, z: float, y: float, dx: float, dz: float);
def hroad(col: int, row: int) -> bool;
def vroad(col: int, row: int) -> bool;
def signal(v: list[float], x: float, z: float, y: float, dx: float, dz: float);
def bench(v: list[float], x: float, z: float, y: float, along_x: bool);
def sign_board(
    b: list[list[float]],
    x: float,
    y: float,
    z: float,
    nx: float,
    nz: float,
    w: float,
    h: float,
    k: int,
);
def awning(
    v: list[float], x: float, z: float, nx: float, nz: float, w: float, y: float, c: list[float]
);
def roof_kit(
    b: list[list[float]], x0: float, z0: float, x1: float, z1: float, y: float, h: int, tall: bool
);
def building(
    b: list[list[float]],
    x0: float,
    z0: float,
    x1: float,
    z1: float,
    h: int,
    cf: float,
    faces: list[bool],
    big: bool,
);
def shop_building(b: list[list[float]], x0: float, z0: float, x1: float, z1: float, police: bool);
def road_tile(g: Game, b: list[list[float]], col: int, row: int, t: int);
def street_props(g: Game, chunks: list[list[list[float]]], ccols: int);
def park_tile(
    g: Game,
    b: list[list[float]],
    col: int,
    row: int,
    wet: bool,
    path_x: bool,
    path_z: bool,
    hub: bool,
);
def build_city_data(g: Game) -> City;
def rail_run(v: list[float], x0: float, z0: float, x1: float, z1: float);
