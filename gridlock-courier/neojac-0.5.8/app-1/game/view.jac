import from js { JsNull, js_array, js_global, js_method, js_set_item }

glob game: Game = make_game(1),
     keys: Keys = Keys(),
     ctx: any = None,
     city: any = None,
     last_ts: float = -1.0,
     clock: float = 0.0,
     reported: bool = False,
     on_round_end: any = None,
     on_submit: any = None;

def plain -> any;
def point_of(p: Point | None) -> any;
def snapshot -> any;
def start_round;
def finish_round;
def debug_catch;
def check_end;
async def press(key: str, ms: float);
async def submit_score(n: any) -> int;
def set_key(key: str, down: bool) -> bool;
def on_key(e: any, down: bool);
def frame(ts: float);
def draw_city;
def draw;
def draw_car(x: float, y: float, angle: float, body: str, roof: str);
def draw_marker(x: float, y: float, fill: str, ring: str, label: str);
def draw_hud;
def draw_overlay(title: str, line1: str, line2: str);
def install(canvas: any, seed: int, round_end: any, submit: any);
