"""Builds the trailer narration from script.json with Kokoro (pip install kokoro-onnx soundfile; ffmpeg on PATH).
Usage: python3 -I make_voice.py script.json MODEL_DIR OUT.mp3 [PARTS_DIR]
PARTS_DIR, if given, also gets the mastered narration split where each voice takes over
(narrator.wav, product.wav) and line by line (line-01.wav on, each with its pause), for the
edit to place on its own.
MODEL_DIR holds kokoro-v1.0.onnx and voices-v1.0.bin (github.com/thewh1teagle/kokoro-onnx releases, model-files-v1.0)."""
import json, os, subprocess, sys, tempfile
import numpy as np, soundfile as sf
from kokoro_onnx import Kokoro

SR = 24000

def ff(args):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"] + args, check=True)

def trim(a, th=0.01):
    i = np.where(np.abs(a) > th)[0]
    return a[max(i[0] - 240, 0): i[-1] + 1200]

def main(script_path, model_dir, out, parts_dir=None):
    sc = json.load(open(script_path))
    k = Kokoro(os.path.join(model_dir, "kokoro-v1.0.onnx"), os.path.join(model_dir, "voices-v1.0.bin"))
    tmp = tempfile.mkdtemp()
    parts = []
    starts = {}  # where each voice first speaks, in samples
    line_starts = []  # where each line starts, in samples
    for ln in sc["lines"]:
        line_starts.append(sum(len(x) for x in parts))
        starts.setdefault(ln["voice"], line_starts[-1])
        v = sc["voices"][ln["voice"]]
        r = 2 ** (-ln["semitones"] / 12)
        s, _ = k.create(ln["text"], voice=v["voice"], speed=min(v["speed"] / r, 1.5), lang=v["lang"])
        s = trim(s)
        if ln["semitones"]:
            a, b = os.path.join(tmp, "a.wav"), os.path.join(tmp, "b.wav")
            sf.write(a, s, SR)
            ff(["-i", a, "-af", f"asetrate={SR}*{r:.5f},aresample={SR}", "-ar", str(SR), b])
            s, _ = sf.read(b, dtype="float32")
        f = int(SR * sc["fade_tail_s"]); s = s.copy(); s[-f:] *= np.linspace(1, 0, f, dtype=np.float32)
        s *= v.get("gain", 1.0)
        parts += [s, np.zeros(int(SR * ln["pause"]), dtype=np.float32)]
    raw = os.path.join(tmp, "raw.wav")
    sf.write(raw, np.concatenate(parts), SR)
    ff(["-i", raw, "-af", sc["master"], "-c:a", "libmp3lame", "-b:a", "160k", out])
    if parts_dir:
        os.makedirs(parts_dir, exist_ok=True)
        mastered = os.path.join(tmp, "mastered.wav")
        ff(["-i", raw, "-af", sc["master"], "-ar", str(SR), mastered])
        m, _ = sf.read(mastered, dtype="float32")
        cuts = sorted(starts.items(), key=lambda kv: kv[1]) + [("", len(m))]
        for (name, a), (_, b) in zip(cuts, cuts[1:]):
            sf.write(os.path.join(parts_dir, name + ".wav"), m[a:b], SR)
        # and each line with the pause after it, line-01.wav on, for the edit to place one by one
        ends = line_starts[1:] + [len(m)]
        for n, (a, b) in enumerate(zip(line_starts, ends), 1):
            sf.write(os.path.join(parts_dir, f"line-{n:02d}.wav"), m[a:b], SR)

if __name__ == "__main__":
    main(*sys.argv[1:5])
