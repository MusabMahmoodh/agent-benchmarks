import from js { js_global }

glob actx: any = None,
     master: any = None,
     eng_gain: any = None,
     eng_osc_a: any = None,
     eng_osc_b: any = None,
     eng_filter: any = None,
     sir_gain: any = None,
     sir_osc: any = None,
     sir_lfo: any = None,
     unlocked: bool = False,
     engine_on: bool = False,
     siren_on: bool = False;

def unlock_audio;
def build_graph -> bool;
def update_sound(moving: bool, speed: float, chasing: bool, live: bool);
def engine_playing -> bool;
def siren_playing -> bool;
def play_shot;
