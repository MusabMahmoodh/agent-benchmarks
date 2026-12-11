// Gridlock Courier sound: everything is synthesised live with the Web Audio API (no audio files).
// - Engine: two detuned sawtooth oscillators plus a sub oscillator through a low-pass filter;
//   their pitch follows the car's speed.
// - Siren: a two-tone wail made by sweeping a square/triangle pair up and down.

type Ctx = AudioContext;

export class Sound {
  private ctx: Ctx | null = null;
  private failed = false;
  private engineGain: GainNode | null = null;
  private engineOscs: OscillatorNode[] = [];
  private engineFilter: BiquadFilterNode | null = null;
  private sirenGain: GainNode | null = null;
  private sirenOscs: OscillatorNode[] = [];
  private sirenLfo: OscillatorNode | null = null;
  /** true while the engine sound is audible */
  engine = false;
  /** true while the siren is audible */
  siren = false;

  /** Creates (or resumes) the audio context. Call from a key press, click, or start(). */
  unlock() {
    if (this.failed) return;
    if (!this.ctx) {
      try {
        const AC: typeof AudioContext | undefined =
          typeof window !== "undefined"
            ? window.AudioContext || (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext
            : undefined;
        if (!AC) { this.failed = true; return; }
        this.ctx = new AC();
        this.build(this.ctx);
      } catch {
        this.failed = true;
        this.ctx = null;
        return;
      }
    }
    if (this.ctx.state === "suspended") void this.ctx.resume().catch(() => {});
  }

  get ready() { return !!this.ctx; }

  private build(ctx: Ctx) {
    const master = ctx.createGain();
    master.gain.value = 0.5;
    master.connect(ctx.destination);

    // engine
    const eg = ctx.createGain();
    eg.gain.value = 0;
    const filter = ctx.createBiquadFilter();
    filter.type = "lowpass";
    filter.frequency.value = 500;
    filter.Q.value = 4;
    filter.connect(eg);
    eg.connect(master);
    const specs: [OscillatorType, number, number][] = [["sawtooth", 1, 0.35], ["sawtooth", 1.01, 0.3], ["square", 0.5, 0.25]];
    for (const [type, mult, vol] of specs) {
      const o = ctx.createOscillator();
      o.type = type;
      o.frequency.value = 45 * mult;
      const g = ctx.createGain();
      g.gain.value = vol;
      o.connect(g); g.connect(filter);
      o.start();
      (o as OscillatorNode & { mult?: number }).mult = mult;
      this.engineOscs.push(o);
    }
    this.engineGain = eg;
    this.engineFilter = filter;

    // siren: an LFO sweeps the oscillator frequency between ~650 and ~1050 Hz
    const sg = ctx.createGain();
    sg.gain.value = 0;
    sg.connect(master);
    const lfo = ctx.createOscillator();
    lfo.type = "triangle";
    lfo.frequency.value = 0.9;
    const depth = ctx.createGain();
    depth.gain.value = 200;
    lfo.connect(depth);
    for (const [type, base, vol] of [["square", 850, 0.06], ["triangle", 852, 0.18]] as [OscillatorType, number, number][]) {
      const o = ctx.createOscillator();
      o.type = type;
      o.frequency.value = base;
      depth.connect(o.frequency);
      const g = ctx.createGain();
      g.gain.value = vol;
      o.connect(g); g.connect(sg);
      o.start();
      this.sirenOscs.push(o);
    }
    lfo.start();
    this.sirenLfo = lfo;
    this.sirenGain = sg;
  }

  /**
   * Sets what should be heard right now.
   * @param speed the car's speed (absolute value is used); 0 = engine silent
   * @param chasing whether the siren should sound
   */
  update(speed: number, chasing: boolean) {
    const ctx = this.ctx;
    const wantEngine = !!ctx && speed !== 0;
    const wantSiren = !!ctx && chasing;
    if (ctx && this.engineGain && this.sirenGain) {
      const t = ctx.currentTime;
      const s = Math.min(1.2, Math.abs(speed) / 270);
      const base = 45 + s * 125; // pitch rises with speed
      for (const o of this.engineOscs) {
        const mult = (o as OscillatorNode & { mult?: number }).mult ?? 1;
        o.frequency.setTargetAtTime(base * mult, t, 0.05);
      }
      this.engineFilter!.frequency.setTargetAtTime(400 + s * 1400, t, 0.05);
      if (wantEngine !== this.engine) this.engineGain.gain.setTargetAtTime(wantEngine ? 0.35 : 0, t, wantEngine ? 0.03 : 0.04);
      if (wantSiren !== this.siren) this.sirenGain.gain.setTargetAtTime(wantSiren ? 0.5 : 0, t, wantSiren ? 0.02 : 0.04);
    }
    this.engine = wantEngine;
    this.siren = wantSiren;
  }

  /** Silences everything immediately. */
  silence() { this.update(0, false); }
}
