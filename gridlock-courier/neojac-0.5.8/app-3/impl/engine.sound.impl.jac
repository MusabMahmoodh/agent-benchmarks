impl Sound.unlock {
    if self.failed {
        return;
    }
    if self.ctx is None {
        try {
            w: any = window;
            maker: any = w.AudioContext;
            if maker is None or not maker {
                maker = w.webkitAudioContext;
            }
            if maker is None or not maker {
                self.failed = True;
                return;
            }
            self.ctx = new(maker);
            self.build();
            self.ready = True;
        } except Exception {
            self.failed = True;
            self.ctx = None;
            return;
        }
    }
    c: any = self.ctx;
    if str(c.state) != "running" {
        try {
            p: any = c.resume();
            if p is not None and p {
                p.catch(lambda (e: any) { return None; });
            }
        } except Exception {

        }
    }
}

impl Sound.build {
    c: any = self.ctx;
    master: any = c.createGain();
    master.gain.value = 0.55;
    master.connect(c.destination);
    self.master = master;
    eg: any = c.createGain();
    eg.gain.value = 0.0;
    flt: any = c.createBiquadFilter();
    flt.type = "lowpass";
    flt.frequency.value = 420.0;
    flt.Q.value = 4.0;
    osc: any = c.createOscillator();
    osc.type = "sawtooth";
    osc.frequency.value = 55.0;
    sub: any = c.createOscillator();
    sub.type = "square";
    sub.frequency.value = 27.5;
    subg: any = c.createGain();
    subg.gain.value = 0.35;
    osc.connect(flt);
    sub.connect(subg);
    subg.connect(flt);
    flt.connect(eg);
    eg.connect(master);
    osc.start();
    sub.start();
    self.eng_gain = eg;
    self.eng_osc = osc;
    self.eng_sub = sub;
    self.eng_filter = flt;
    sg: any = c.createGain();
    sg.gain.value = 0.0;
    so: any = c.createOscillator();
    so.type = "triangle";
    so.frequency.value = 900.0;
    lfo: any = c.createOscillator();
    lfo.type = "sine";
    lfo.frequency.value = 0.9;
    depth: any = c.createGain();
    depth.gain.value = 280.0;
    lfo.connect(depth);
    depth.connect(so.frequency);
    so.connect(sg);
    sg.connect(master);
    so.start();
    lfo.start();
    self.sir_gain = sg;
    self.sir_osc = so;
    self.sir_lfo = lfo;
}

impl Sound.set_engine(on: bool, speed: float) {
    if not self.ready {
        self.engine_on = False;
        return;
    }
    c: any = self.ctx;
    now: float = c.currentTime;
    v = abs(speed) / MAX_FWD;
    if v > 1.0 {
        v = 1.0;
    }
    if on {
        self.eng_osc.frequency.setTargetAtTime(48.0 + 132.0 * v, now, 0.05);
        self.eng_sub.frequency.setTargetAtTime(24.0 + 66.0 * v, now, 0.05);
        self.eng_filter.frequency.setTargetAtTime(380.0 + 1300.0 * v, now, 0.05);
    }
    if on != self.engine_on {
        self.eng_gain.gain.cancelScheduledValues(now);
        self.eng_gain.gain.setTargetAtTime(0.22 if on else 0.0, now, 0.04 if on else 0.02);
        self.engine_on = on;
    }
}

impl Sound.set_siren(on: bool) {
    if not self.ready {
        self.siren_on = False;
        return;
    }
    if on == self.siren_on {
        return;
    }
    c: any = self.ctx;
    now: float = c.currentTime;
    self.sir_gain.gain.cancelScheduledValues(now);
    self.sir_gain.gain.setTargetAtTime(0.13 if on else 0.0, now, 0.03 if on else 0.02);
    self.siren_on = on;
}

impl Game.unlock_sound {
    self.audio.unlock();
    self.update_sound();
}

impl Game.update_sound {
    if not self.running {
        self.chasing = False;
    }
    self.audio.set_engine(self.running and not self.on_foot and self.speed != 0.0, self.speed);
    self.audio.set_siren(self.running and self.chasing);
}
