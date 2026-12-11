import from js { JsNull, js_array, js_global, js_method, js_set_item }

glob game: Game = make_game(1),
     keys: Keys = Keys(),
     ctx: any = None,
     city: any = None,
     last_ts: float = -1.0,
     clock: float = 0.0,
     reported: bool = False,
     on_round_end: any = None,
     on_submit: any = None,
     cam: Cam = Cam(),
     hud_cv: any = None,
     hud_key: str = "",
     last_draw: float = -1.0,
     mini_cv: any = None,
     mini_ctx: any = None,
     mini_bg: any = None,
     mini_scale: float = 0.1;

def plain -> any;
def point_of(p: Point | None) -> any;
def snapshot -> any;
def start_round;
def finish_round;
def debug_catch;
def check_end;
def sync_sound;
async def press(key: any, ms: float);
def debug_pickup;
def toggle_camera;
def toggle_car;
def debug_wanted(n: any);
async def submit_score(n: any) -> int;
def set_key(key: str, down: bool) -> bool;
def on_key(e: any, down: bool);
def frame(ts: float);
def draw;
def hud_state -> str;
def draw_hud;
def draw_overlay(title: str, line1: str, line2: str);
def build_minimap;
def draw_minimap;
def minimap_markers -> any;
def terrain_at(x: float, y: float) -> str;
def debug_teleport(x: float, y: float, heading: float);
def install(canvas: any, seed: int, round_end: any, submit: any);
