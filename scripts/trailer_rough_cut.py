"""scripts/trailer_rough_cut.py <clips dir> <music> <out.mp4> [--vo <dir>]

Rough cut of the v0.5.0 trailer from the renders in <clips dir> (and their logs beside it,
for when things happen): where the plan has one shot per style it uses the gritty render
again, with a white flash for the style change. The radio skips open it and Redline synth3 comes
in at PRE. Optional narration: --vo <dir> holding make_voice.py's line-NN.wav parts."""
import argparse, json, os, subprocess

ap = argparse.ArgumentParser()
ap.add_argument("clips")
ap.add_argument("music")
ap.add_argument("out")
ap.add_argument("--vo", default="")
ap.add_argument("--logo", default="", help="the end card video (trailer_logo.py); else a plain title")
a = ap.parse_args()
# Absolute paths: the concat list is read from parts/, and a relative logo would be taken for a
# scenario clip by style_changes.
a.out = os.path.abspath(a.out)
a.logo = os.path.abspath(a.logo) if a.logo else ""
W = os.path.join(os.path.dirname(a.out), "parts")
os.makedirs(W, exist_ok=True)
FF = "ffmpeg"  # on PATH
FONT = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"
BAR = 1.538462
# The game plays the rotor only for its pilot, so the scripted intro records none: it's made
# here with the game's formula (flyable_helicopter.gd _fill_rotor: noise in sin^3 beats, ~18 a
# second) plus a low thump. Loud beside the camera, fading as it flies off under the radio.
ROTOR = ("aevalsrc=exprs='1.7*(2*random(0)-1)*pow(max(sin(2*PI*17.5*t),0),3)"
         "+1.4*sin(2*PI*52*t)*pow(max(sin(2*PI*17.5*t),0),4)':s=48000:d={d}")
ROTOR_IN_S, ROTOR_PEAK_S, ROTOR_OUT_S = 0.9, 1.4, 2.6  # from nothing, a brief peak beside the camera, then away
PRE = 5.0  # the music comes in here, as the last radio skip lands on Redline FM
m = lambda bars: bars * BAR
# The music is cut to the picture (it is music for a video): Redline synth3's sections, in
# music time, are radio 0, swell 6.15, verse 9.23, chorus 21.54, break 33.85, build 46.15,
# final 49.23, end 73.85-83.54. Cut on bar lines to about 60 s: the chorus to 4 bars, the
# break to 6, the final to 6, the end to 4.
MUSIC_KEEP = [(0.0, 21.538 + m(4)), (33.846, 33.846 + m(6)), (46.154, 49.231 + m(6)), (73.846, 73.846 + m(4))]
END_S = m(4)  # the end card runs with the music's end
# The narration, line by line (make_voice.py's parts dir, line-NN.wav), placed on its scene:
# (first line, last line, trailer seconds).
NARRATION = [(1, 2, 5.0), (3, 5, 10.3), (6, 11, 17.0), (12, 13, 42.2)]  # one dog... one bad day: together
PRODUCT_AFTER_END_CARD_S = 0.8  # lines 14-15 on the end card


def esc(t):
    return t.replace("\\", "\\\\").replace(":", "\\:").replace("'", "’").replace(",", "\\,")


def label(text):
    return (f"drawtext=fontfile='{FONT}':text='{esc(text)}':x=40:y=36:fontsize=34:fontcolor=white:"
            "box=1:boxcolor=black@0.55:boxborderw=14")


LOGO_FONT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trailer", "fonts", "inter", "Inter-wght.ttf")


def title(text, size=96, y="(h-text_h)/2", start=0.0, font=FONT):
    return (f"drawtext=fontfile='{font}':text='{esc(text)}':x=(w-text_w)/2:y={y}:fontsize={size}:"
            f"fontcolor=white:borderw=4:bordercolor=black@0.7:enable='gte(t,{start})'")


def says(who, line):
    """The owner's line in that style (packs/code430-story-the-bone/missions.v1.json), as a subtitle."""
    return (f"drawtext=fontfile='{FONT}':text='{esc(who + ': ' + line)}':x=(w-text_w)/2:y=h-150:"
            "fontsize=46:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=18:enable='gte(t,0.3)'")


FLASH = "fade=t=in:st=0:d=0.35:color=white"  # a style change, mocked with one style
FREEZE_S = 1.0  # the arrest photo holds this long


def arrest_photo(stamp):
    """The first frame held, as a booking photo: a camera flash, the colour drained, a stamp."""
    return ["trim=end_frame=1", "loop=loop=-1:size=1:start=0", "setpts=N/60/TB",
            "hue=s=0.12", "eq=contrast=1.2:brightness=-0.03",
            "fade=t=in:st=0:d=0.25:color=white",
            f"drawtext=fontfile='{FONT}':text='{esc(stamp)}':x=(w-text_w)/2:y=h*0.68:fontsize=150:"
            "fontcolor=0xd8241c:borderw=6:bordercolor=white:enable='gte(t,0.12)'"]


def ev(name, word):
    """When `word` (a step, or "busted") first shows in a render's log, in clip time. An event
    wait logs "<word> happened" or "<word> timed out"; only the first counts."""
    for line in open(os.path.join(a.clips, "..", name + ".log")):
        f = line.split()
        if len(f) >= 3 and f[0] == "scenario:" and f[2] == word:
            if "timed" in f[3:4]:
                continue
            return float(f[1])
    raise SystemExit(f"{name}: no {word} in its log")


t_meet = ev("meet-gritty", "start_mission")
t_grab = ev("grab-gritty", "interact")
t_pick = ev("getaway-gritty", "interact")
t_arrive = ev("home-gritty", "still") - 2.0  # she hands Biscuit the bone

# (clip or None, in, duration, filters). Every scene is recorded in all three styles (the same
# timing in each); a white flash marks each change of style. Pre-roll first: helicopter, then two radio skips.
segs = [
    ("helicopter-gritty", 16.0, 2.0, []),
    ("street-live", 5.0, 2.0, []),        # skip 1: gritty -> dystopia, the signs flip
    ("street-live", 11.0, 1.0, []),       # skip 2 lands on Redline FM: clean
    ("street-live", 12.0, m(6), [title("Your stories. Your rules.", start=m(4))]),
    ("meet-gritty", ev("meet-gritty", "exit_vehicle") - 1.8, m(2), []),  # verse: she pulls up at the park
    ("meet-gritty", t_meet - 1.6, m(2), [FLASH, says("Biscuit's owner", "They took his bone.")]),  # the job
    ("meet-dystopia", t_meet - 1.6, m(2), [FLASH, says("Biscuit's owner", "Repossessed. His bone. On a payment plan.")]),
    ("meet-clean", t_meet + 1.5, m(2), [FLASH, says("Biscuit's owner", "The cats took Biscuit's bone again!")]),  # and off
    ("grab-gritty", t_grab - m(2) - 0.4, m(2), []),         # chorus (4 bars): into the turf
    ("grab-clean", t_grab - 0.4, m(2), [FLASH]),            # the grab, and they bolt
    ("bust-gritty", 14.0, m(2), []),                         # break (6 bars): she cuts away
    ("arrest-dystopia", max(0.0, ev("arrest-dystopia", "busted") - (m(2) - FREEZE_S) - 0.45), m(2) - FREEZE_S, [FLASH]),  # caught (never before the clip starts)
    ("arrest-dystopia", ev("arrest-dystopia", "busted") - 0.45, FREEZE_S, arrest_photo("BUSTED")),  # held: the photo
    ("arrest-clean", ev("arrest-clean", "busted") - 1.4, m(2), [FLASH]),  # netted, tagged out; the bone drops
    ("getaway-gritty", t_pick - 2.0, m(2), []),             # build: she scoops up the bone
    ("getaway-dystopia", t_pick + 1.0, m(2), [FLASH]),             # final (6 bars): away with it
    ("home-clean", t_arrive - m(4) + 2.5, m(4), [FLASH, title("Story complete: The Bone", 90, start=m(4) - 2.4)]),
    (a.logo or None, 0, END_S, ([] if a.logo else [title("CODE430", 170, "h/2-190")]) + [
                           title("Make your own open-world stories.", 56, "h/2+20", font=LOGO_FONT if a.logo else FONT),
                           title("github.com/Code430Game", 44, "h/2+120", font=LOGO_FONT if a.logo else FONT)]),
]


def dur(path):
    return float(subprocess.run(["ffprobe", "-v", "error",
                                 "-show_entries", "format=duration", "-of", "csv=p=0", path],
                                capture_output=True, text=True, check=True).stdout)


STYLES = ("gritty", "dystopia", "clean")


def style_changes(clip):
    """[(clip time, style)] for a clip: a scene recorded in one style, or (the live street) the
    set_style steps in its log, in order."""
    if clip is None or os.path.isabs(clip):
        return []
    if clip.rsplit("-", 1)[-1] in STYLES:
        return [(0.0, clip.rsplit("-", 1)[-1])]
    scen = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "trailer", "scenarios",
                        clip.rsplit("-", 1)[0] + ".json")
    steps = json.load(open(scen))["steps"]
    styles = [st["style"] for st in steps if st.get("do") == "set_style"]
    times = [float(l.split()[1]) for l in open(os.path.join(a.clips, "..", clip + ".log"))
             if l.startswith("scenario: ") and l.split()[2] == "set_style"]
    return list(zip(times, styles))


def corner(clip, t0, d):
    """The style in the top right corner, quietly, so the cuts read as one scene in three styles."""
    out = []
    ch = style_changes(clip)
    for k, (at, style) in enumerate(ch):
        a0, a1 = max(at - t0, 0.0), min((ch[k + 1][0] if k + 1 < len(ch) else 1e9) - t0, d)
        if a1 > a0:
            out.append(f"drawtext=fontfile='{LOGO_FONT}':text='{style.upper()}':x=w-text_w-56:y=44:fontsize=28:"
                       f"fontcolor=white@0.85:box=1:boxcolor=black@0.35:boxborderw=10:enable='between(t,{a0:.3f},{a1:.3f})'")
    return out


segs = [(clip, t0, d, vf + corner(clip, t0, d)) for clip, t0, d, vf in segs]
parts, t, starts = [], 0.0, []
for i, (clip, t0, d, vf) in enumerate(segs):
    out = os.path.join(W, f"{i:02d}.mp4")
    chain = ",".join(["scale=1920:1080,fps=60,setsar=1"] + vf)
    if clip:
        src_path = clip if os.path.isabs(clip) else os.path.join(a.clips, clip + ".mp4")
        if t0 < 0:
            t0 = dur(src_path) + t0
        src = ["-ss", f"{t0:.3f}", "-t", f"{d:.3f}", "-i", src_path]
    else:
        src = ["-f", "lavfi", "-t", f"{d:.3f}", "-i", "color=c=0x101418:s=1920x1080:r=60"]
    subprocess.run([FF, "-v", "error", "-y", *src, "-vf", chain, "-t", f"{d:.3f}", "-an", "-c:v", "libx264",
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
# No talk radio in the trailer (it takes too long to read as talk). The dial turns like a real
# radio's: each song drifts off pitch (a frequency shift) and sinks into static, and the next song
# rises out of the static back to pitch. Deep Crypt (the street render's) under the gritty street,
# Hilltop FM (radio/hilltop.wav, recorded from the game's Music bus) under dystopia, then Redline
# tunes in with the music at PRE.
DETUNE_HZ = 380.0


def detune(t0, t1, v0, v1, steps=10):
    """asendcmd steps moving afreqshift's shift from v0 to v1 between t0 and t1 (stream time)."""
    return ";".join(f"{t0 + (t1 - t0) * k / steps:.3f} afreqshift shift {v0 + (v1 - v0) * k / steps:.1f}"
                    for k in range(steps + 1))


def static(d, fade_in, fade_out, at):
    """Radio static: pink-ish hiss with crackle, band-limited like a speaker, placed at `at` s."""
    return (f"aevalsrc='0.5*(random(0)*2-1)+0.35*gt(random(1),0.985)*(random(2)*2-1)':s=48000:d={d},"
            "highpass=f=300,lowpass=f=5200,"
            f"afade=t=in:d={fade_in}:curve=qsin,afade=t=out:st={d - fade_out:.3f}:d={fade_out}:curve=qsin,"
            f"volume=0.9,aformat=channel_layouts=stereo,adelay={int(at*1000)}|{int(at*1000)}")


hilltop = os.path.join(a.clips, "..", "radio", "hilltop.wav")
fc = (f"[1:a]atrim=16:18,asetpts=PTS-STARTPTS,aformat=sample_rates=48000:channel_layouts=stereo[a1];"
      # Deep Crypt 2.0-3.35: off pitch and down into the static from 2.9
      f"[2:a]atrim=6.3:7.65,asetpts=PTS-STARTPTS,aformat=sample_rates=48000:channel_layouts=stereo,"
      f"asendcmd=c='{detune(0.9, 1.3, 0.0, -DETUNE_HZ)}',afreqshift=shift=0,"
      "afade=t=out:st=1.0:d=0.35,adelay=2000|2000[crypt];"
      # Hilltop FM 3.25-4.45: up out of the static to pitch, then off again into the next static
      f"[4:a]atrim=2:3.2,asetpts=PTS-STARTPTS,aformat=sample_rates=48000:channel_layouts=stereo,"
      f"asendcmd=c='{detune(0.0, 0.3, DETUNE_HZ, 0.0)};{detune(0.85, 1.2, 0.0, -DETUNE_HZ, 8)}',"
      f"afreqshift=shift={DETUNE_HZ},afade=t=in:d=0.25,afade=t=out:st=0.85:d=0.35,adelay=3250|3250[hill];"
      f"{static(0.75, 0.25, 0.3, 2.85)}[st1];"
      f"{static(1.3, 0.3, 0.4, 3.95)}[st2];"
      "[a1][crypt][hill][st1][st2]amix=inputs=5:normalize=0:duration=longest[city];"
      + ROTOR.format(d=PRE + 0.5) + ",lowpass=f=2400,aformat=channel_layouts=stereo,"
      f"afade=t=in:d={ROTOR_IN_S}:curve=qsin,afade=t=out:st={ROTOR_PEAK_S}:d={ROTOR_OUT_S}:curve=exp,"
      "alimiter=limit=0.89:level=false[rotor];"
      "[city][rotor]amix=inputs=2:normalize=0:duration=longest[pre];")
inputs += ["-i", hilltop]  # input 4
cuts = []
for k, (s0, s1) in enumerate(MUSIC_KEEP):
    fc += f"[3:a]atrim={s0:.3f}:{s1:.3f},asetpts=PTS-STARTPTS[mk{k}];"
    cuts.append(f"[mk{k}]")
music = cuts[0]
for k in range(1, len(cuts)):
    fc += f"{music}{cuts[k]}acrossfade=d=0.06[mx{k}];"
    music = f"[mx{k}]"
# Redline tunes in: up out of the last static to pitch over its first 0.35 s. Only that piece
# goes through afreqshift: the filter thins the bass even at no shift, so the song after it is
# left untouched.
TUNE_IN_S = 0.4
fc += (f"{music}asplit[mtune][mrest];"
       f"[mtune]atrim=0:{TUNE_IN_S},asetpts=PTS-STARTPTS,"
       f"asendcmd=c='{detune(0.0, 0.35, DETUNE_HZ, 0.0)}',afreqshift=shift={DETUNE_HZ},afade=t=in:d=0.2[mt];"
       f"[mrest]atrim={TUNE_IN_S},asetpts=PTS-STARTPTS[mr];"
       f"[mt][mr]concat=n=2:v=0:a=1,adelay={int(PRE*1000)}|{int(PRE*1000)}[mus0];")
end_card = starts[-1]
if a.vo:
    # The approved narration (trailer/voice/script.json, built by
    # make_voice.py with a parts dir), each group of lines on its scene, the product voice on
    # the end card.
    groups = NARRATION + [(14, 15, end_card + PRODUCT_AFTER_END_CARD_S)]
    n_in = 5  # after video, heli, street, music, hilltop
    for j, (first, last, at) in enumerate(groups):
        names = [f"line-{n:02d}" for n in range(first, last + 1)]
        for name in names:
            inputs += ["-i", os.path.join(a.vo, name + ".wav")]
        ins = "".join(f"[{n_in + k}:a]" for k in range(len(names)))
        n_in += len(names)
        fc += (f"{ins}concat=n={len(names)}:v=0:a=1,aformat=sample_rates=48000:channel_layouts=stereo,"
               f"adelay={int(at*1000)}|{int(at*1000)}[v{j}];")
    vs = "".join(f"[v{j}]" for j in range(len(groups)))
    fc += (f"{vs}amix=inputs={len(groups)}:normalize=0:duration=longest[vo];[vo]asplit[vo1][vo2];"
           "[mus0][vo1]sidechaincompress=threshold=0.05:ratio=4:attack=30:release=500[mus];"
           "[pre][mus][vo2]amix=inputs=3:normalize=0:duration=longest")
else:
    fc += "[mus0]anull[mus];[pre][mus]amix=inputs=2:normalize=0:duration=longest"
fc += f",afade=t=out:st={t-2.5:.2f}:d=2.5[a]"
subprocess.run([FF, "-v", "error", "-y", *inputs, "-filter_complex", fc, "-map", "0:v", "-map", "[a]",
                "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest", a.out], check=True)
print("wrote", a.out, f"{t:.1f} s")
