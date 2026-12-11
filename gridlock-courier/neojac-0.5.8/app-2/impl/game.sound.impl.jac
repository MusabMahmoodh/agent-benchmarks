impl start_audio {
    if audio_ctx is not None {
        if str(audio_ctx.state) == "suspended" {
            try {
                audio_ctx.resume();
            } except Exception {
            }
        }
        return;
    }
    ctor: any = globalThis.AudioContext or globalThis.webkitAudioContext;
    if not ctor {
        return;
    }
    try {
        ac: any = new(ctor);
    } except Exception {
        return;
    }
    audio_ctx = ac;
    now = ac.currentTime;
    audio_master = ac.createGain();
    audio_master.gain.value = 0.9;
    audio_master.connect(ac.destination);

    engine_gain = ac.createGain();
    engine_gain.gain.setValueAtTime(0.0, now);
    engine_filter = ac.createBiquadFilter();
    engine_filter.type = "lowpass";
    engine_filter.frequency.value = 600.0;
    engine_filter.Q.value = 4.0;
    engine_osc = ac.createOscillator();
    engine_osc.type = "sawtooth";
    engine_osc.frequency.value = 50.0;
    engine_sub = ac.createOscillator();
    engine_sub.type = "square";
    engine_sub.frequency.value = 25.0;
    sub_gain: any = ac.createGain();
    sub_gain.gain.value = 0.5;
    engine_osc.connect(engine_filter);
    engine_sub.connect(sub_gain);
    sub_gain.connect(engine_filter);
    engine_filter.connect(engine_gain);
    engine_gain.connect(audio_master);
    engine_osc.start();
    engine_sub.start();

    siren_gain = ac.createGain();
    siren_gain.gain.setValueAtTime(0.0, now);
    siren_osc = ac.createOscillator();
    siren_osc.type = "triangle";
    siren_osc.frequency.value = 820.0;
    siren_lfo = ac.createOscillator();
    siren_lfo.type = "sine";
    siren_lfo.frequency.value = 0.6;
    lfo_depth: any = ac.createGain();
    lfo_depth.gain.value = 260.0;
    siren_lfo.connect(lfo_depth);
    lfo_depth.connect(siren_osc.frequency);
    siren_osc.connect(siren_gain);
    siren_gain.connect(audio_master);
    siren_osc.start();
    siren_lfo.start();

    if str(ac.state) == "suspended" {
        try {
            ac.resume();
        } except Exception {
        }
    }
    update_audio();
}

impl update_audio {
    w = world;
    want_engine = audio_ctx is not None and w.running and (not w.over) and (not w.on_foot) and abs(w.speed) > 0.01;
    want_siren = audio_ctx is not None and w.running and (not w.over) and w.chasing;
    if audio_ctx is None {
        engine_on = False;
        siren_on = False;
        return;
    }
    now = audio_ctx.currentTime;
    spd = abs(w.speed);
    if want_engine {
        frac = min(1.0, spd / MAX_SPEED);
        engine_osc.frequency.setTargetAtTime(45.0 + frac * 140.0, now, 0.05);
        engine_sub.frequency.setTargetAtTime((45.0 + frac * 140.0) / 2.0, now, 0.05);
        engine_filter.frequency.setTargetAtTime(400.0 + frac * 1400.0, now, 0.05);
        engine_gain.gain.setTargetAtTime(0.16 + frac * 0.08, now, 0.04);
    } elif engine_on {
        engine_gain.gain.setTargetAtTime(0.0, now, 0.03);
    }
    if want_siren and not siren_on {
        siren_gain.gain.setTargetAtTime(0.14, now, 0.03);
    } elif siren_on and not want_siren {
        siren_gain.gain.setTargetAtTime(0.0, now, 0.03);
    }
    engine_on = want_engine;
    siren_on = want_siren;
}
