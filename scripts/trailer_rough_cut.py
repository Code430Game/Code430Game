"""scripts/trailer_rough_cut.py <clips dir> <music> <out.mp4> [--vo <dir>]

Rough cut of the v0.5.0 trailer: one style (gritty) where per-style shots are planned,
stand-ins or slates for scenes not shot yet. The radio skips open it and Redline synth3 comes
in at PRE. Optional narration: --vo <dir> with world.wav, rules.wav, make.wav."""
import argparse, os, subprocess

ap = argparse.ArgumentParser()
ap.add_argument("clips")
ap.add_argument("music")
ap.add_argument("out")
ap.add_argument("--vo", default="")
a = ap.parse_args()
W = os.path.join(os.path.dirname(a.out), "parts")
os.makedirs(W, exist_ok=True)
FF = "ffmpeg"  # on PATH
FONT = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"
BAR = 1.538462
PRE = 5.0  # the music comes in here, as the last radio skip lands on Redline FM
m = lambda bars: bars * BAR


def esc(t):
    return t.replace("\\", "\\\\").replace(":", "\\:").replace("'", "’").replace(",", "\\,")


def label(text):
    return (f"drawtext=fontfile='{FONT}':text='{esc(text)}':x=40:y=36:fontsize=34:fontcolor=white:"
            "box=1:boxcolor=black@0.55:boxborderw=14")


def title(text, size=96, y="(h-text_h)/2", start=0.0):
    return (f"drawtext=fontfile='{FONT}':text='{esc(text)}':x=(w-text_w)/2:y={y}:fontsize={size}:"
            f"fontcolor=white:borderw=4:bordercolor=black@0.7:enable='gte(t,{start})'")


# (clip or None, in, duration, filters). Pre-roll first: helicopter, then two radio skips.
segs = [
    ("helicopter-gritty", 16.0, 2.0, []),
    ("street-live", 5.0, 2.0, []),        # skip 1: gritty -> dystopia, the signs flip
    ("street-live", 11.0, 1.0, []),       # skip 2 lands on Redline FM: clean
    ("street-live", 12.0, m(6), [title("Your stories. Your rules.", start=m(4))]),
    ("bust-gritty", 1.5, m(4), [label("STAND-IN: the meet (not shot yet)")]),
    ("bust-gritty", 8.5, m(2), [label("STAND-IN: the meet (not shot yet)")]),
    ("bust-gritty", 12.0, m(2), [label("STAND-IN: they head for the turf")]),
    ("bust-gritty", 14.5, m(4), [label("STAND-IN: the grab (not shot yet)")]),
    (None, 0, m(4), [title("THE GRAB", 110, "h/2-120"), title("not shot yet", 50, "h/2+20")]),
    ("bust-gritty", -m(8), m(8), []),     # the bust and the dropped bone: the clip's last 8 bars
    (None, 0, m(2), [title("Player 1 scoops up the bone", 70, "h/2-60"), title("not shot yet", 44, "h/2+40")]),
    ("street-live", 13.0, m(6), [label("STAND-IN: the getaway (not shot yet)")]),
    ("helicopter-gritty", 20.0, m(6), [label("STAND-IN: the getaway (not shot yet)")]),
    (None, 0, m(4), [title("Story complete: The Bone", 90)]),
    (None, 0, m(4) + 4.0, [title("CODE430", 170, "h/2-190"),
                           title("Make your own open-world stories.", 56, "h/2+20"),
                           title("github.com/Code430Game", 44, "h/2+120")]),
]


def dur(path):
    return float(subprocess.run(["ffprobe", "-v", "error",
                                 "-show_entries", "format=duration", "-of", "csv=p=0", path],
                                capture_output=True, text=True, check=True).stdout)


parts, t, starts = [], 0.0, []
for i, (clip, t0, d, vf) in enumerate(segs):
    out = os.path.join(W, f"{i:02d}.mp4")
    chain = ",".join(["scale=1920:1080,fps=60,setsar=1"] + vf)
    if clip:
        src_path = os.path.join(a.clips, clip + ".mp4")
        if t0 < 0:
            t0 = dur(src_path) + t0
        src = ["-ss", f"{t0:.3f}", "-t", f"{d:.3f}", "-i", src_path]
    else:
        src = ["-f", "lavfi", "-t", f"{d:.3f}", "-i", "color=c=0x101418:s=1920x1080:r=60"]
    subprocess.run([FF, "-v", "error", "-y", *src, "-vf", chain, "-an", "-c:v", "libx264",
                    "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", out], check=True)
    parts.append(out)
    starts.append(t)
    t += d

lst = os.path.join(W, "list.txt")
open(lst, "w").write("".join(f"file '{p}'\n" for p in parts))
video = os.path.join(W, "video.mp4")
subprocess.run([FF, "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", lst, "-c", "copy", video], check=True)

heli = os.path.join(a.clips, "helicopter-gritty.mp4")
street = os.path.join(a.clips, "street-live.mp4")
inputs = ["-i", video, "-i", heli, "-i", street, "-i", a.music]
fc = ("[1:a]atrim=16:18,asetpts=PTS-STARTPTS[a1];"
      "[2:a]atrim=5:7,asetpts=PTS-STARTPTS[a2];"
      "[2:a]atrim=11:12,asetpts=PTS-STARTPTS,afade=t=out:st=0.7:d=0.3[a3];"
      "[a1][a2][a3]concat=n=3:v=0:a=1[pre];"
      f"[3:a]adelay={int(PRE*1000)}|{int(PRE*1000)}[mus0];")
end_card = starts[-1]
if a.vo:
    # world over the radio intro, rules with the title, make on the end card
    lines = [("world", PRE + 0.6), ("rules", starts[3] + m(4)), ("make", end_card + 0.8)]
    for j, (name, at) in enumerate(lines):
        inputs += ["-i", os.path.join(a.vo, name + ".wav")]
        fc += f"[{4+j}:a]aformat=channel_layouts=stereo,volume=8dB,adelay={int(at*1000)}|{int(at*1000)}[v{j}];"
    fc += ("[v0][v1][v2]amix=inputs=3:normalize=0:duration=longest[vo];[vo]asplit[vo1][vo2];"
           "[mus0][vo1]sidechaincompress=threshold=0.05:ratio=4:attack=30:release=500[mus];"
           "[pre][mus][vo2]amix=inputs=3:normalize=0:duration=longest")
else:
    fc += "[mus0]anull[mus];[pre][mus]amix=inputs=2:normalize=0:duration=longest"
fc += f",afade=t=out:st={t-2.5:.2f}:d=2.5[a]"
subprocess.run([FF, "-v", "error", "-y", *inputs, "-filter_complex", fc, "-map", "0:v", "-map", "[a]",
                "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest", a.out], check=True)
print("wrote", a.out, f"{t:.1f} s")
