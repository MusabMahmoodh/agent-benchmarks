impl unlock_audio {
    unlocked = True;
    if actx is None {
        build_graph();
    }
    if actx is not None and str(actx.state) == "suspended" {
        actx.resume();
    }
}

impl build_graph -> bool {
    g = js_global("globalThis");
    cls = g.AudioContext;
    if not cls {
        cls = g.webkitAudioContext;
    }
    if not cls {
        return False;
    }
    ac = new(cls);
    now = ac.currentTime;
    m = ac.createGain();
    m.gain.value = 0.5;
    m.connect(ac.destination);
    eg = ac.createGain();
    eg.gain.setValueAtTime(0.0, now);
    ef = ac.createBiquadFilter();
    ef.type = "lowpass";
    ef.frequency.value = 600.0;
    ef.Q.value = 4.0;
    ea = ac.createOscillator();
    ea.type = "sawtooth";
    ea.frequency.value = 50.0;
    eb = ac.createOscillator();
    eb.type = "square";
    eb.frequency.value = 25.0;
    ebg = ac.createGain();
    ebg.gain.value = 0.5;
    ea.connect(ef);
    eb.connect(ebg);
    ebg.connect(ef);
    ef.connect(eg);
    eg.connect(m);
    sg = ac.createGain();
    sg.gain.setValueAtTime(0.0, now);
    so = ac.createOscillator();
    so.type = "triangle";
    so.frequency.value = 760.0;
    lfo = ac.createOscillator();
    lfo.type = "sine";
    lfo.frequency.value = 0.9;
    depth = ac.createGain();
    depth.gain.value = 260.0;
    lfo.connect(depth);
    depth.connect(so.frequency);
    so.connect(sg);
    sg.connect(m);
    ea.start();
    eb.start();
    so.start();
    lfo.start();
    actx = ac;
    master = m;
    eng_gain = eg;
    eng_osc_a = ea;
    eng_osc_b = eb;
    eng_filter = ef;
    sir_gain = sg;
    sir_osc = so;
    sir_lfo = lfo;
    return True;
}

impl update_sound(moving: bool, speed: float, chasing: bool, live: bool) {
    want_engine = unlocked and live and moving;
    want_siren = unlocked and live and chasing;
    if actx is not None {
        now = actx.currentTime;
        if want_engine {
            s = min(abs(speed), 300.0);
            f = 42.0 + s * 0.55;
            eng_osc_a.frequency.setTargetAtTime(f, now, 0.05);
            eng_osc_b.frequency.setTargetAtTime(f * 0.5, now, 0.05);
            eng_filter.frequency.setTargetAtTime(400.0 + s * 6.0, now, 0.05);
        }
        if want_engine != engine_on {
            eng_gain.gain.cancelScheduledValues(now);
            eng_gain.gain.setTargetAtTime(0.18 if want_engine else 0.0, now, 0.04);
        }
        if want_siren != siren_on {
            sir_gain.gain.cancelScheduledValues(now);
            sir_gain.gain.setTargetAtTime(0.12 if want_siren else 0.0, now, 0.03);
        }
    }
    engine_on = want_engine;
    siren_on = want_siren;
}

impl engine_playing -> bool {
    return engine_on;
}

impl siren_playing -> bool {
    return siren_on;
}

impl play_shot {
    if actx is None or not unlocked {
        return;
    }
    now = actx.currentTime;
    o = actx.createOscillator();
    o.type = "square";
    o.frequency.setValueAtTime(520.0, now);
    o.frequency.exponentialRampToValueAtTime(60.0, now + 0.14);
    g = actx.createGain();
    g.gain.setValueAtTime(0.32, now);
    g.gain.exponentialRampToValueAtTime(0.001, now + 0.16);
    o.connect(g);
    g.connect(master);
    o.start(now);
    o.stop(now + 0.18);
}
