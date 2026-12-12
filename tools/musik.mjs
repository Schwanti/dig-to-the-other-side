// Erzeugt die Musik des Spiels: vier Spuren mit gleicher Länge und gleichem Takt,
// die im Spiel synchron laufen und je nach Ort ein- und ausgeblendet werden.
// Aufruf im Projektordner (braucht Node und ffmpeg):  node tools/musik.mjs
import { spawnSync } from 'node:child_process';
import { mkdirSync } from 'node:fs';

const SR = 44100, BPM = 88, BARS = 32;
const BEAT = 60 / BPM;
const N = Math.round(BARS * 4 * BEAT * SR);
const OUT = 'assets/music';

// Fester Zufall, damit jeder Lauf dieselbe Musik ergibt
let seed = 4711;
const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 2 ** 32; };
const noise = () => rnd() * 2 - 1;

const STEP = { C: 0, D: 2, E: 4, F: 5, G: 7, A: 9, B: 11 };
const hz = (name) => {
  const [, l, s, o] = name.match(/^([A-G])(#?)(\d)$/);
  return 440 * 2 ** ((STEP[l] + (s ? 1 : 0) + (o - 4) * 12 - 9) / 12);
};

// ---------- Akkorde: 8 Takte je Teil, Ablauf A A B A ----------
const VOICE = { G: ['G3', 'B3', 'D4', 'G4'], Em: ['E3', 'B3', 'E4', 'G4'], C: ['C3', 'C4', 'E4', 'G4'], D: ['D3', 'A3', 'D4', 'F#4'], Am: ['A3', 'C4', 'E4', 'A4'] };
const ROOT = { G: 'G2', Em: 'E2', C: 'C2', D: 'D2', Am: 'A2' };
const A = ['G', 'Em', 'C', 'D', 'G', 'Em', 'Am', 'D'], B = ['C', 'G', 'Am', 'Em', 'C', 'G', 'Am', 'D'];
const CHORDS = [...A, ...A, ...B, ...A];

// Melodie: Ton:Länge in Schlägen, "-" ist eine Pause
const MEL_A = ['B4:1 D5:1 G5:1.5 E5:.5', 'E5:1 D5:.5 B4:.5 G4:2', 'E5:1 G5:1 A5:1 G5:1', 'F#5:1.5 E5:.5 D5:2',
  'B4:1 D5:1 G5:1.5 A5:.5', 'B5:1 A5:.5 G5:.5 E5:2', 'C5:1 E5:1 D5:.5 C5:.5 A4:1', 'A4:1 B4:.5 C5:.5 D5:2'];
const MEL_B = ['E5:2 G5:1 E5:1', 'D5:3 -:1', 'C5:2 E5:1 C5:1', 'B4:3 -:1', 'E5:1 G5:1 C6:1.5 B5:.5', 'B5:1 G5:1 D5:2', 'E5:1 C5:1 A4:1 C5:1', 'D5:3 -:1'];

// ---------- Klänge ----------
const track = () => [new Float64Array(N), new Float64Array(N)];

/** Mischt fn(t) ab Schlag `beat` in die Spur. Was über das Ende hinausklingt, beginnt vorne: nahtlose Schleife. */
function add(tr, beat, dur, vol, pan, fn) {
  const start = Math.round(beat * BEAT * SR), n = Math.round(dur * SR);
  const l = vol * Math.cos((pan + 1) * Math.PI / 4), r = vol * Math.sin((pan + 1) * Math.PI / 4);
  for (let i = 0; i < n; i++) {
    const fade = Math.min(1, (n - i) / 800);
    const x = fn(i / SR) * fade, j = (start + i) % N;
    tr[0][j] += x * l; tr[1][j] += x * r;
  }
}
const TAU = Math.PI * 2;
const pluck = (f) => (t) => {            // Ukulele
  let x = 0;
  for (let k = 1; k <= 7; k++) x += Math.sin(k * 0.9) / k * Math.sin(TAU * f * k * (1 + 0.0003 * k * k) * t) * Math.exp(-t * (2.2 + 1.3 * k));
  return x * Math.min(1, t * 700);
};
const marimba = (f) => (t) => Math.min(1, t * 900) * (Math.sin(TAU * f * t) * Math.exp(-t * 4.5)
  + 0.25 * Math.sin(TAU * f * 3.93 * t) * Math.exp(-t * 14) + 0.06 * Math.sin(TAU * f * 9.5 * t) * Math.exp(-t * 35));
const bass = (f) => (t) => Math.min(1, t * 200) * (Math.sin(TAU * f * t) + 0.35 * Math.sin(TAU * 2 * f * t) + 0.1 * Math.sin(TAU * 3 * f * t)) * Math.exp(-t * 2);
const whistle = (f, len) => (t) => {     // Pfeifen mit leichtem Vibrato
  const ph = TAU * f * t + 0.035 * f / 100 * Math.sin(TAU * 5.2 * t) * Math.min(1, t * 2.5);
  return Math.min(1, t * 18) * Math.min(1, Math.max(0, len - t) * 9) * (Math.sin(ph) + 0.08 * Math.sin(2 * ph) + 0.012 * noise());
};
const pad = (f, len) => (t) => {         // Weicher Flächenklang
  let x = 0;
  for (const d of [0.9965, 1, 1.0035]) for (let k = 1; k <= 4; k++) x += Math.sin(TAU * f * d * k * t + k * d * 40) / (k * k);
  return x * Math.min(1, t / 0.9) * Math.min(1, Math.max(0, len - t) / 0.9) / 3;
};
const shaker = () => { let p = 0; return (t) => { const n = noise(), y = n - p; p = n; return y * Math.min(1, t * 120) * Math.exp(-t * 45); }; };

/** Hall: läuft zweimal über die Schleife, damit der Nachhall vom Ende schon am Anfang klingt. */
function reverb(tr, wet, size, damp) {
  for (let ch = 0; ch < 2; ch++) {
    const inp = tr[ch], out = new Float64Array(N);
    const combs = [1557, 1617, 1491, 1422, 1277, 1356].map((d) => ({ b: new Float64Array(Math.round((d + ch * 23) * size)), i: 0, lp: 0 }));
    const alls = [225, 556, 441].map((d) => ({ b: new Float64Array(d + ch * 23), i: 0 }));
    for (let pass = 0; pass < 2; pass++) for (let n = 0; n < N; n++) {
      let y = 0;
      for (const c of combs) {
        const v = c.b[c.i]; y += v;
        c.lp = v * (1 - damp) + c.lp * damp;
        c.b[c.i] = inp[n] * 0.12 + c.lp * 0.84;
        if (++c.i === c.b.length) c.i = 0;
      }
      for (const a of alls) {
        const v = a.b[a.i], w = y + v * 0.5;
        a.b[a.i] = w; y = v - w * 0.5;
        if (++a.i === a.b.length) a.i = 0;
      }
      out[n] = y;
    }
    for (let n = 0; n < N; n++) inp[n] += out[n] * wet;
  }
}

/** Zufällig wirkendes, aber musikalisches Ungefähr: kleine Unterschiede in Lautstärke und Zeit. */
const human = (b) => Math.max(0, b + noise() * 0.012);

function melody(tr, firstBar, bars, play) {
  bars.forEach((bar, i) => {
    let b = (firstBar + i) * 4;
    for (const tok of bar.split(' ')) {
      const [note, len] = tok.split(':');
      if (note !== '-') play(tr, b, hz(note), Number(len));
      b += Number(len);
    }
  });
}

// ---------- Garten: sonnig, gezupft, gepfiffen ----------
function garten() {
  const tr = track();
  CHORDS.forEach((c, bar) => {
    const v = VOICE[c].map(hz), b = bar * 4;
    [0, 2, 1, 3, 2, 1, 3, 2].forEach((s, i) =>
      add(tr, human(b + i / 2 + (i % 2 ? 0.06 : 0)), 1.4, i % 4 === 0 ? 0.3 : 0.2, -0.35, pluck(v[s])));
    add(tr, b, 1.8, 0.22, 0, bass(hz(ROOT[c])));
    add(tr, b + 2.5, 1.0, 0.13, 0, bass(hz(ROOT[c]) * 1.5));
    if (bar >= 8) for (const [o, g] of [[1, 0.05], [2.56, 0.025], [3, 0.05]]) add(tr, human(b + o), 0.15, g, 0.4, shaker());
  });
  const mar = (t, b, f) => add(t, human(b), 1.2, 0.26, 0.35, marimba(f));
  const whi = (t, b, f, len) => add(t, b, len * BEAT, 0.1, 0.15, whistle(f, len * BEAT));
  melody(tr, 0, MEL_A, mar);
  melody(tr, 8, MEL_A, whi);
  melody(tr, 16, MEL_B, whi);
  melody(tr, 24, MEL_A, (t, b, f, len) => { mar(t, b, f); if (len >= 1.5) whi(t, b, f / 2, len); });
  reverb(tr, 0.5, 0.9, 0.35);
  return tr;
}

// ---------- Loch: dieselben Akkorde, dunkler und leerer ----------
const DARK = (c) => (c === 'G' ? 'Em' : c);
function loch() {
  const tr = track();
  CHORDS.forEach((c0, bar) => {
    const c = DARK(c0), v = VOICE[c].map(hz), b = bar * 4, len = 4 * BEAT + 0.9;
    v.slice(0, 3).forEach((f, i) => add(tr, b, len, 0.075, (i - 1) * 0.5, pad(f, len)));
    const pattern = [[[0, 3], [1.5, 2], [3, 1]], [[0.5, 2], [2, 3]], [[0, 1], [1.5, 3], [2.5, 2]], [[1, 2]]][bar % 4];
    for (const [o, s] of pattern) for (let e = 0; e < 3; e++)      // Echo im Schacht
      add(tr, b + o + e * 0.75, 1.6, 0.2 * 0.42 ** e, e % 2 ? 0.6 : -0.3, marimba(v[s]));
  });
  reverb(tr, 1.1, 1.5, 0.45);
  return tr;
}

// ---------- Tiefe: Grollen und ferne Schläge, kommt mit den Metern dazu ----------
function tiefe() {
  const tr = track();
  CHORDS.forEach((c0, bar) => {
    const f = hz(ROOT[DARK(c0)]) / 2, b = bar * 4, len = 4 * BEAT + 0.6;
    add(tr, b, len, 0.3, 0, (t) => Math.min(1, t / 0.6) * Math.min(1, Math.max(0, len - t) / 0.6)
      * (Math.sin(TAU * f * t) + 0.5 * Math.sin(TAU * 2 * f * t) + 0.22 * Math.sin(TAU * 3.01 * f * t)) * (0.85 + 0.15 * Math.sin(TAU * t / BEAT / 2)));
    if (bar % 4 === 3) add(tr, b + 2, 3.5, 0.1, bar % 8 === 3 ? -0.7 : 0.7, (t) => Math.min(1, t * 60) * Math.exp(-t * 1.6)
      * (Math.sin(TAU * 164.8 * t) + 0.6 * Math.sin(TAU * 454 * t) * Math.exp(-t * 2) + 0.4 * Math.sin(TAU * 890 * t) * Math.exp(-t * 4)));
  });
  // Grollen: zweifach gefiltertes Rauschen, an der Nahtstelle überblendet
  const x = 2 * SR;
  for (let ch = 0; ch < 2; ch++) {
    let a = 0, b = 0;
    const r = new Float64Array(N + x);
    for (let i = 0; i < N + x; i++) { a += 0.012 * (noise() - a); b += 0.012 * (a - b); r[i] = b; }
    for (let i = 0; i < N; i++) {
      const k = i / x;
      tr[ch][i] += 1.6 * (i < x ? r[i] * Math.sqrt(k) + r[N + i] * Math.sqrt(1 - k) : r[i]);
    }
  }
  reverb(tr, 0.7, 1.6, 0.6);
  return tr;
}

// ---------- Lampe: tickender Puls, wenn das Licht ausgeht ----------
function lampe() {
  const tr = track();
  for (let bar = 0; bar < BARS; bar++) for (let i = 0; i < 8; i++) {
    const b = bar * 4 + i / 2, f = hz(i === 3 || i === 6 ? 'B3' : 'E3');
    add(tr, b, 0.35, i % 4 === 0 ? 0.4 : 0.26, i % 2 ? 0.3 : -0.3, (t) => pluck(f)(t) * Math.exp(-t * 9));
    if (i % 4 === 0) add(tr, b, 0.5, 0.45, 0, (t) => Math.sin(TAU * (48 * t + 2.2 * (1 - Math.exp(-t * 30)))) * Math.exp(-t * 11));
    if (i % 2) add(tr, b, 0.08, 0.05, 0.5, shaker());
  }
  reverb(tr, 0.35, 1, 0.5);
  return tr;
}

// ---------- Ausgeben ----------
mkdirSync(OUT, { recursive: true });
const PEAK = 10 ** (-6 / 20);
for (const [name, make, rmsDb] of [['garten', garten, -21], ['loch', loch, -22], ['tiefe', tiefe, -23], ['lampe', lampe, -24]]) {
  const tr = make();
  let sum = 0, peak = 0;
  for (const c of tr) for (const v of c) { sum += v * v; peak = Math.max(peak, Math.abs(v)); }
  const gain = Math.min(10 ** (rmsDb / 20) / Math.sqrt(sum / (2 * N)), PEAK / peak);
  const buf = Buffer.alloc(N * 8);
  for (let i = 0; i < N; i++) { buf.writeFloatLE(tr[0][i] * gain, i * 8); buf.writeFloatLE(tr[1][i] * gain, i * 8 + 4); }
  const seam = Math.abs(tr[0][0] - tr[0][N - 1]) * gain;
  const file = `${OUT}/${name}.ogg`;
  const res = spawnSync('ffmpeg', ['-v', 'error', '-y', '-f', 'f32le', '-ar', SR, '-ac', 2, '-i', '-', '-map_metadata', '-1', '-c:a', 'libvorbis', '-q:a', 4, file], { input: buf, maxBuffer: 1 << 28 });
  if (res.status !== 0) throw new Error(String(res.stderr || res.error));
  console.log(`${file}  ${(N / SR).toFixed(2)} s  Spitze ${(20 * Math.log10(peak * gain)).toFixed(1)} dB  RMS ${(20 * Math.log10(Math.sqrt(sum / (2 * N)) * gain)).toFixed(1)} dB  Naht ${seam.toFixed(4)}`);
}
