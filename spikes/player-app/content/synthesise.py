"""Speak pieces.json with Kokoro and record when each piece starts: python synthesise.py work_dir"""
import json, sys, time
import numpy as np, soundfile as sf, torch
from kokoro import KPipeline

W = sys.argv[1]; SR = 24000
torch.set_num_threads(10)
pipe = KPipeline(lang_code="b", repo_id="hexgrad/Kokoro-82M")
d = json.load(open(f"{W}/pieces.json")); P = d["pieces"]
audio, pos, line, began = [], 0, [], time.time()

def add(a):
    global pos
    audio.append(a); pos += len(a)
def gap(s): add(np.zeros(int(SR * s), dtype=np.float32))
def say(text, voice):
    n = pos
    for r in pipe(text, voice=voice): add(r.audio.numpy())
    if pos == n: print("NO AUDIO", text[:80], flush=True)

say(d["intro"], "bf_emma"); gap(.8)
for i, p in enumerate(P):
    line.append(dict(kind=p["kind"], t=round(pos / SR * 1000), text=p.get("text"), name=p.get("name"), image=p.get("n")))
    if p["kind"] == "section":
        if i: gap(.5); line[-1]["t"] = round(pos / SR * 1000); say(p["text"].rstrip(".") + ("" if p["text"][-1] in "!?" else "."), "bf_emma"); gap(.6)
    elif p["kind"] == "image": gap(1.0)          # room for the app's chime
    else:
        if p.get("name"): say(p["name"] + ".", "bf_emma"); gap(.12)
        say(p["say"], p["voice"])
        nxt = P[i + 1] if i + 1 < len(P) else {}
        gap(.55 if nxt.get("voice") != p["voice"] else .38)
line[0]["t"] = 0
sf.write(f"{W}/post.wav", np.concatenate(audio), SR)
json.dump(dict(title=d["title"], source=d["source"], durationMs=round(pos / SR * 1000), items=line), open(f"{W}/post.json", "w"), ensure_ascii=False)
print(f"DONE {pos/SR/60:.1f} min of audio in {(time.time()-began)/60:.1f} min", flush=True)
