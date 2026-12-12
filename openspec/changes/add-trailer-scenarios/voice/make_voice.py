"""Builds the trailer narration from script.json with Kokoro (pip install kokoro-onnx soundfile; ffmpeg on PATH).
Usage: python3 -I make_voice.py script.json MODEL_DIR OUT.mp3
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

def main(script_path, model_dir, out):
    sc = json.load(open(script_path))
    k = Kokoro(os.path.join(model_dir, "kokoro-v1.0.onnx"), os.path.join(model_dir, "voices-v1.0.bin"))
    tmp = tempfile.mkdtemp()
    parts = []
    for ln in sc["lines"]:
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

if __name__ == "__main__":
    main(*sys.argv[1:4])
