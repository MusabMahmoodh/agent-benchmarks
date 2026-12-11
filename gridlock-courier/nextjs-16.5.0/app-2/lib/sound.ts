// Gridlock Courier sound: everything is synthesised with the Web Audio API (no audio files).
export type SoundFlags = { engine: boolean; siren: boolean };
export type SoundInput = { moving: boolean; speed: number; chasing: boolean; active: boolean };

export class SoundSystem {
  private ctx: AudioContext | null = null;
  private engineGain: GainNode | null = null;
  private engineOsc: OscillatorNode[] = [];
  private engineFilter: BiquadFilterNode | null = null;
  private sirenGain: GainNode | null = null;
  private sirenOsc: OscillatorNode | null = null;
  private flags: SoundFlags = { engine: false, siren: false };
  private failed = false;

  get ready() { return !!this.ctx; }

  // Called from a key press, a click or start(): create (or resume) the audio context.
  unlock() {
    if (this.failed) return;
    try {
      if (!this.ctx) this.build();
      if (this.ctx && this.ctx.state !== "running") this.ctx.resume().catch(() => { /* not allowed yet */ });
    } catch (err) {
      console.warn("Web Audio unavailable", err);
      this.failed = true;
      this.ctx = null;
    }
  }

  private build() {
    const AC: typeof AudioContext | undefined =
      (window as any).AudioContext || (window as any).webkitAudioContext;
    if (!AC) { this.failed = true; return; }
    const ctx = new AC();
    const master = ctx.createGain();
    master.gain.value = 0.5;
    master.connect(ctx.destination);

    // Engine: a sawtooth plus a square an octave below, through a low-pass filter.
    const eg = ctx.createGain();
    eg.gain.value = 0;
    const filt = ctx.createBiquadFilter();
    filt.type = "lowpass";
    filt.frequency.value = 500;
    filt.Q.value = 4;
    filt.connect(eg);
    eg.connect(master);
    const o1 = ctx.createOscillator(); o1.type = "sawtooth"; o1.frequency.value = 50;
    const o2 = ctx.createOscillator(); o2.type = "square"; o2.frequency.value = 25;
    const g2 = ctx.createGain(); g2.gain.value = 0.5;
    o1.connect(filt); o2.connect(g2); g2.connect(filt);
    // a little rumble: slow wobble on the pitch
    const lfo = ctx.createOscillator(); lfo.frequency.value = 9;
    const lfoG = ctx.createGain(); lfoG.gain.value = 2.5;
    lfo.connect(lfoG); lfoG.connect(o1.frequency);
    o1.start(); o2.start(); lfo.start();

    // Siren: a triangle tone swept up and down by a slow sine LFO (a "wail").
    const sg = ctx.createGain();
    sg.gain.value = 0;
    sg.connect(master);
    const so = ctx.createOscillator(); so.type = "triangle"; so.frequency.value = 780;
    const sl = ctx.createOscillator(); sl.type = "sine"; sl.frequency.value = 0.9;
    const slG = ctx.createGain(); slG.gain.value = 260;
    sl.connect(slG); slG.connect(so.frequency);
    so.connect(sg);
    so.start(); sl.start();

    this.ctx = ctx;
    this.engineGain = eg; this.engineOsc = [o1, o2]; this.engineFilter = filt;
    this.sirenGain = sg; this.sirenOsc = so;
  }

  // Bring the audio graph in line with the game; returns which sounds are playing.
  update(inp: SoundInput): SoundFlags {
    const ctx = this.ctx;
    if (!ctx) { this.flags = { engine: false, siren: false }; return { ...this.flags }; }
    const engine = inp.active && inp.moving;
    const siren = inp.active && inp.chasing;
    const t = ctx.currentTime;
    if (engine) {
      const s = Math.min(1, Math.abs(inp.speed) / 270);
      const f = 45 + s * 125; // pitch rises with speed
      this.engineOsc[0].frequency.setTargetAtTime(f, t, 0.05);
      this.engineOsc[1].frequency.setTargetAtTime(f / 2, t, 0.05);
      this.engineFilter!.frequency.setTargetAtTime(350 + s * 1400, t, 0.05);
    }
    if (engine !== this.flags.engine) {
      this.engineGain!.gain.cancelScheduledValues(t);
      this.engineGain!.gain.setTargetAtTime(engine ? 0.35 : 0, t, engine ? 0.03 : 0.02);
    }
    if (siren !== this.flags.siren) {
      this.sirenGain!.gain.cancelScheduledValues(t);
      this.sirenGain!.gain.setTargetAtTime(siren ? 0.18 : 0, t, siren ? 0.03 : 0.02);
    }
    this.flags = { engine, siren };
    return { ...this.flags };
  }
}
