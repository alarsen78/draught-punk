// Tiny procedural darksynth / chiptune sequencer built on the Web Audio API.
// No samples: every sound is an oscillator or a burst of noise.

export const BPM = 96;
const STEP = 60 / BPM / 4;          // one 16th note in seconds
const LOOKAHEAD = 0.12;             // how far ahead notes are scheduled (s)
const TICK_MS = 25;                 // how often the scheduler wakes up

const midiToHz = (m) => 440 * Math.pow(2, (m - 69) / 12);

// One chord per bar: A minor, Bb (the semitone above: instant menace), D minor, E major.
const CHORDS = [
  { bass: 33, arp: [57, 60, 64, 69], pad: [45, 48, 52] }, // Am
  { bass: 34, arp: [58, 62, 65, 70], pad: [46, 50, 53] }, // Bb
  { bass: 26, arp: [57, 62, 65, 69], pad: [50, 53, 57] }, // Dm
  { bass: 28, arp: [56, 59, 64, 68], pad: [44, 47, 52] }, // E
];
const ARP_PATTERN = [0, 1, 2, 3, 2, 1, 0, 1];

// Rolling 16th-note bass: octave jumps (in semitones) per step, null = rest.
const BASS_PATTERN = [0, 0, 12, 0, 0, 0, 12, 0, 0, 0, 12, 0, 0, 12, 0, 12];

// Lead melody, one entry per chord: [step, midi note, length in steps].
// Leans on semitone clashes (A-Bb) and a creeping chromatic line back home.
const LEAD = [
  [[0, 69, 4], [4, 70, 4], [8, 69, 6], [14, 64, 2]],
  [[0, 70, 6], [6, 69, 2], [8, 65, 4], [12, 62, 4]],
  [[0, 65, 4], [4, 64, 4], [8, 62, 6], [14, 69, 2]],
  [[0, 68, 8], [8, 71, 4], [12, 70, 4]],
];

// 16-bar arrangement: intro, full assault (twice through), breakdown with a riser.
function section(bar) {
  const b = bar % 16;
  if (b < 4) return { drums: 'intro', lead: false, stabs: false, arp: false, pad: 0.8 };
  if (b < 12) return { drums: 'full', lead: b >= 8, stabs: true, arp: true, pad: 0.5 };
  return { drums: 'none', lead: false, stabs: false, arp: true, pad: 1.2, riser: b === 15 };
}

// NES-style pulse wave with a given duty cycle.
function pulseWave(ctx, duty) {
  const n = 64;
  const real = new Float32Array(n);
  const imag = new Float32Array(n);
  for (let i = 1; i < n; i++) real[i] = (2 * Math.sin(i * Math.PI * duty)) / (i * Math.PI);
  return ctx.createPeriodicWave(real, imag);
}

function driveCurve(k) {
  const n = 1024;
  const c = new Float32Array(n);
  for (let i = 0; i < n; i++) {
    const x = (i / (n - 1)) * 2 - 1;
    c[i] = Math.tanh(k * x) / Math.tanh(k);
  }
  return c;
}

export function createMusic() {
  const ctx = new (window.AudioContext || window.webkitAudioContext)();

  // master -> compressor -> speakers
  const comp = ctx.createDynamicsCompressor();
  comp.threshold.value = -16;
  comp.ratio.value = 5;
  comp.connect(ctx.destination);
  const master = ctx.createGain();
  master.gain.value = 0;
  master.connect(comp);

  // distortion bus for bass, kick and stabs
  const drive = ctx.createWaveShaper();
  drive.curve = driveCurve(6);
  drive.oversample = '4x';
  const driveOut = ctx.createGain();
  driveOut.gain.value = 0.45;
  drive.connect(driveOut).connect(master);

  // dotted-8th echo with a darkening filter in the feedback loop
  const delay = ctx.createDelay(1);
  delay.delayTime.value = STEP * 3;
  const fb = ctx.createGain();
  fb.gain.value = 0.45;
  const fbFilter = ctx.createBiquadFilter();
  fbFilter.type = 'lowpass';
  fbFilter.frequency.value = 1600;
  const wet = ctx.createGain();
  wet.gain.value = 0.35;
  delay.connect(fbFilter).connect(fb).connect(delay);
  delay.connect(wet).connect(master);

  const pulse25 = pulseWave(ctx, 0.25);

  const noise = ctx.createBuffer(1, ctx.sampleRate * 2, ctx.sampleRate);
  const nd = noise.getChannelData(0);
  for (let i = 0; i < nd.length; i++) nd[i] = Math.random() * 2 - 1;

  // ------------------------------------------------------------ voices
  function tone(t, midi, dur, { wave = 'square', gain = 0.2, cutoff = 4000, cutoffEnd = null,
    q = 0.7, attack = 0.005, release = 0.06, send = 0, vibrato = 0, detune = 0, out = master } = {}) {
    const osc = ctx.createOscillator();
    if (typeof wave === 'string') osc.type = wave; else osc.setPeriodicWave(wave);
    osc.frequency.value = midiToHz(midi);
    osc.detune.value = detune;

    if (vibrato) {
      const lfo = ctx.createOscillator();
      const depth = ctx.createGain();
      lfo.frequency.value = 4.5;
      depth.gain.setValueAtTime(0, t);
      depth.gain.linearRampToValueAtTime(vibrato, t + Math.min(dur, 0.5));
      lfo.connect(depth).connect(osc.detune);
      lfo.start(t);
      lfo.stop(t + dur + release + 0.05);
    }

    const filter = ctx.createBiquadFilter();
    filter.type = 'lowpass';
    filter.Q.value = q;
    filter.frequency.setValueAtTime(cutoff, t);
    if (cutoffEnd !== null) filter.frequency.exponentialRampToValueAtTime(cutoffEnd, t + dur + release);
    const env = ctx.createGain();
    env.gain.setValueAtTime(0, t);
    env.gain.linearRampToValueAtTime(gain, t + attack);
    env.gain.setValueAtTime(gain, t + Math.max(attack, dur));
    env.gain.exponentialRampToValueAtTime(0.0001, t + dur + release);

    osc.connect(filter).connect(env).connect(out);
    if (send) {
      const s = ctx.createGain();
      s.gain.value = send;
      env.connect(s).connect(delay);
    }
    osc.start(t);
    osc.stop(t + dur + release + 0.05);
  }

  const kicks = [];                 // scheduled kick times, for syncing visuals

  function kick(t) {
    kicks.push(t);
    const osc = ctx.createOscillator();
    const env = ctx.createGain();
    osc.frequency.setValueAtTime(190, t);
    osc.frequency.exponentialRampToValueAtTime(34, t + 0.16);
    env.gain.setValueAtTime(1.4, t);
    env.gain.exponentialRampToValueAtTime(0.0001, t + 0.5);
    osc.connect(env).connect(drive);
    osc.start(t);
    osc.stop(t + 0.55);
    noiseHit(t, { type: 'highpass', freq: 3000, gain: 0.15, decay: 0.015 }); // beater click
  }

  function noiseHit(t, { type, freq, freqEnd = null, q = 1, gain, decay, attack = 0, send = 0 }) {
    const src = ctx.createBufferSource();
    src.buffer = noise;
    const filter = ctx.createBiquadFilter();
    filter.type = type;
    filter.Q.value = q;
    filter.frequency.setValueAtTime(freq, t);
    if (freqEnd !== null) filter.frequency.exponentialRampToValueAtTime(freqEnd, t + attack + decay);
    const env = ctx.createGain();
    if (attack) {
      env.gain.setValueAtTime(0.0001, t);
      env.gain.exponentialRampToValueAtTime(gain, t + attack);
    } else {
      env.gain.setValueAtTime(gain, t);
    }
    env.gain.exponentialRampToValueAtTime(0.0001, t + attack + decay);
    src.connect(filter).connect(env).connect(master);
    if (send) {
      const s = ctx.createGain();
      s.gain.value = send;
      env.connect(s).connect(delay);
    }
    src.start(t);
    src.stop(t + attack + decay + 0.05);
  }

  const snare = (t) => {
    noiseHit(t, { type: 'bandpass', freq: 1500, q: 0.7, gain: 0.7, decay: 0.32, send: 0.6 });
    tone(t, 54, 0.04, { wave: 'triangle', gain: 0.35, release: 0.1 });
  };
  const hat = (t, accent) =>
    noiseHit(t, { type: 'highpass', freq: 8000, gain: accent ? 0.09 : 0.04, decay: accent ? 0.06 : 0.025 });

  // rising noise sweep that builds into the drop
  const riser = (t) =>
    noiseHit(t, { type: 'bandpass', freq: 300, freqEnd: 7000, q: 2, gain: 0.35,
      attack: STEP * 15, decay: STEP * 0.8 });

  // ------------------------------------------------------------ sequencer
  function scheduleStep(step, t) {
    const s = step % 16;
    const bar = Math.floor(step / 16);
    const chord = CHORDS[bar % 4];
    const sec = section(bar);

    if (s === 0) {
      // dark, detuned drone pad
      for (const m of chord.pad) {
        for (const d of [-14, 14]) {
          tone(t, m, STEP * 15, { wave: 'sawtooth', gain: 0.028 * sec.pad, cutoff: 500,
            attack: 0.8, release: 0.6, detune: d });
        }
      }
      // distorted chord stab on the downbeat
      if (sec.stabs) {
        for (const m of chord.pad) {
          tone(t, m + 12, STEP * 2, { wave: 'sawtooth', gain: 0.06, cutoff: 2500, cutoffEnd: 300,
            release: 0.2, send: 0.3, out: drive });
        }
      }
      if (sec.riser) riser(t);
    }

    // rolling distorted bass with a sub underneath
    const oct = BASS_PATTERN[s];
    if (oct !== null) {
      const accent = s % 4 === 0;
      tone(t, chord.bass + 12 + oct, STEP * 0.75, { wave: 'sawtooth', gain: accent ? 0.22 : 0.16,
        cutoff: accent ? 1800 : 1100, cutoffEnd: 180, q: 4, release: 0.04, out: drive });
    }
    if (s % 4 === 0) {
      tone(t, chord.bass, STEP * 3.5, { wave: 'sine', gain: 0.22, release: 0.05 });
    }

    // low, cold arpeggio
    if (sec.arp) {
      const a = chord.arp[ARP_PATTERN[s % ARP_PATTERN.length]];
      tone(t, a, STEP * 0.5, { wave: pulse25, gain: 0.045, cutoff: 2200, release: 0.05, send: 0.55 });
    }

    // menacing detuned saw lead
    if (sec.lead) {
      for (const [at, m, len] of LEAD[bar % 4]) {
        if (at === s) {
          for (const d of [-10, 10]) {
            tone(t, m, STEP * len * 0.95, { wave: 'sawtooth', gain: 0.05, cutoff: 2000, q: 2,
              attack: 0.03, release: 0.25, send: 0.5, vibrato: 14, detune: d });
          }
        }
      }
    }

    // drums
    if (sec.drums === 'full') {
      if (s % 4 === 0) kick(t);
      if (s === 4 || s === 12) snare(t);
      hat(t, s % 4 === 2);
    } else if (sec.drums === 'intro') {
      if (s === 0 || s === 8) kick(t);
      if (s % 2 === 0) hat(t, s % 4 === 2);
    }
  }

  let step = 0;
  let nextTime = 0;
  let timer = null;

  function tick() {
    while (nextTime < ctx.currentTime + LOOKAHEAD) {
      scheduleStep(step, nextTime);
      nextTime += STEP;
      step++;
    }
  }

  return {
    async start() {
      await ctx.resume();
      if (timer) return;
      nextTime = ctx.currentTime + 0.05;
      master.gain.cancelScheduledValues(ctx.currentTime);
      master.gain.setTargetAtTime(0.55, ctx.currentTime, 0.05);
      timer = setInterval(tick, TICK_MS);
      tick();
    },
    stop() {
      if (!timer) return;
      clearInterval(timer);
      timer = null;
      master.gain.cancelScheduledValues(ctx.currentTime);
      master.gain.setTargetAtTime(0, ctx.currentTime, 0.05);
    },
    // 1 right on a kick, decaying towards 0 until the next one.
    kickPulse() {
      const now = ctx.currentTime - (ctx.outputLatency || ctx.baseLatency || 0);
      while (kicks.length > 1 && kicks[1] <= now) kicks.shift();
      if (!kicks.length || kicks[0] > now) return 0;
      return Math.exp(-(now - kicks[0]) * 7);
    },
    dispose() {
      if (timer) clearInterval(timer);
      timer = null;
      ctx.close();
    },
  };
}
