import from js { js_global }

glob tex_seed: int = 12345;

def rnd -> float;
def rgb(r: float, g: float, b: float) -> str;
def rgba(r: float, g: float, b: float, a: float) -> str;
def new_canvas(w: int, h: int) -> any;
def speckle(c: any, w: int, h: int, n: int, lo: float, hi: float, alpha: float, size: int);
def asphalt_fill(c: any, w: int, h: int);
def paint_asphalt -> any;
def paint_road(crossing: bool) -> any;
def paint_pave -> any;
def paint_grass -> any;
def paint_roof -> any;
def window_pane(c: any, x: float, y: float, w: float, h: float, kind: int);
def paint_office -> any;
def paint_brick -> any;
def paint_stucco -> any;
def paint_shop -> any;
def paint_signs -> any;
def paint_water -> any;
def paint_sky(sun_u: float, sun_v: float) -> any;
