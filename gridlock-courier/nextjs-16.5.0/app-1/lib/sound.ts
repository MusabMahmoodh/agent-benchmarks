// Game sound, synthesised live with the Web Audio API (no audio files).
type Ctx = AudioContext;

export class SoundEngine {
  private ctx: Ctx | null = null;
  private master: GainNode | null = null;
  private engineGain: GainNode | null = null;
  private engineOsc: OscillatorNode[] = [];
  private engineFilter: BiquadFilterNode | null = null;
  private sirenGain: GainNode | null = null;
  private sirenOsc: OscillatorNode | null = null;
  private enabled = false;
  engineOn = false;
  sirenOn = false;

  /** Called from a key press, click or start(): creates/resumes the audio context. */
  unlock() {
    this.enabled = true;
    try {
      if (!this.ctx) this.build();
      if (this.ctx && this.ctx.state !== "running") void this.ctx.resume().catch(() => {});
    } catch {
      /* no audio available; state still tracks what would play */
    }
  }

  isEnabled() {
    return this.enabled;
  }

  private build() {
    const AC: typeof AudioContext | undefined =
      typeof window !== "undefined"
        ? window.AudioContext || (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext
        : undefined;
    if (!AC) return;
    const ctx = new AC();
    this.ctx = ctx;
    const master = ctx.createGain();
    master.gain.value = 0.5;
    master.connect(ctx.destination);
    this.master = master;

    // Engine: a sawtooth plus a sub-octave square, through a low-pass filter.
    const eg = ctx.createGain();
    eg.gain.value = 0;
    const filter = ctx.createBiquadFilter();
    filter.type = "lowpass";
    filter.frequency.value = 600;
    filter.Q.value = 4;
    filter.connect(eg);
    eg.connect(master);
    const o1 = ctx.createOscillator();
    o1.type = "sawtooth";
    o1.frequency.value = 55;
    const o2 = ctx.createOscillator();
    o2.type = "square";
    o2.frequency.value = 27.5;
    const sub = ctx.createGain();
    sub.gain.value = 0.5;
    o1.connect(filter);
    o2.connect(sub).connect(filter);
    o1.start();
    o2.start();
    this.engineOsc = [o1, o2];
    this.engineFilter = filter;
    this.engineGain = eg;

    // Siren: a triangle tone whose pitch is swept up and down by a slow LFO.
    const sg = ctx.createGain();
    sg.gain.value = 0;
    sg.connect(master);
    const so = ctx.createOscillator();
    so.type = "triangle";
    so.frequency.value = 850;
    const lfo = ctx.createOscillator();
    lfo.type = "sine";
    lfo.frequency.value = 0.9;
    const lfoAmt = ctx.createGain();
    lfoAmt.gain.value = 300;
    lfo.connect(lfoAmt).connect(so.frequency);
    so.connect(sg);
    so.start();
    lfo.start();
    this.sirenOsc = so;
    this.sirenGain = sg;
  }

  /** Called every frame with what should be heard. */
  update(engine: boolean, speed: number, siren: boolean) {
    this.engineOn = this.enabled && engine;
    this.sirenOn = this.enabled && siren;
    const ctx = this.ctx;
    if (!ctx || !this.engineGain || !this.sirenGain || !this.engineFilter) return;
    const t = ctx.currentTime;
    const s = Math.min(1.2, Math.abs(speed) / 260);
    const f = 45 + s * 150; // pitch rises with speed
    this.engineOsc[0].frequency.setTargetAtTime(f, t, 0.05);
    this.engineOsc[1].frequency.setTargetAtTime(f / 2, t, 0.05);
    this.engineFilter.frequency.setTargetAtTime(400 + s * 1600, t, 0.05);
    this.engineGain.gain.setTargetAtTime(this.engineOn ? 0.18 + s * 0.12 : 0, t, 0.04);
    this.sirenGain.gain.setTargetAtTime(this.sirenOn ? 0.12 : 0, t, 0.03);
  }

  /** A gunshot: a short burst of filtered noise. */
  shot() {
    const ctx = this.ctx;
    if (!ctx || !this.master || !this.enabled) return;
    try {
      const n = Math.floor(ctx.sampleRate * 0.18);
      const buf = ctx.createBuffer(1, n, ctx.sampleRate);
      const data = buf.getChannelData(0);
      for (let i = 0; i < n; i++) data[i] = (Math.random() * 2 - 1) * Math.exp((-i / n) * 7);
      const src = ctx.createBufferSource();
      src.buffer = buf;
      const lp = ctx.createBiquadFilter();
      lp.type = "lowpass";
      lp.frequency.value = 2400;
      const g = ctx.createGain();
      g.gain.value = 0.5;
      src.connect(lp);
      lp.connect(g);
      g.connect(this.master);
      src.start();
    } catch {
      /* no audio */
    }
  }

  /** Silence everything immediately (round over). */
  silence() {
    this.engineOn = false;
    this.sirenOn = false;
    if (!this.ctx || !this.engineGain || !this.sirenGain) return;
    const t = this.ctx.currentTime;
    this.engineGain.gain.cancelScheduledValues(t);
    this.engineGain.gain.setValueAtTime(0, t);
    this.sirenGain.gain.cancelScheduledValues(t);
    this.sirenGain.gain.setValueAtTime(0, t);
  }
}
