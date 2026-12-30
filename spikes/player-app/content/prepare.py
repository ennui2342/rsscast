"""Turn one FreshRSS article (HTML) into speakable, timed pieces: python3 -I prepare.py article.html out.json"""
import html, json, re, sys

DROP = re.compile(r"^(Thumbnail by|Subscribe now|Share$|Leave a comment$|Buy my book|Listen to this post:?$|Log in to listen$|\[\d+\]$)"
                  r"|is a reader-supported publication|^The Daily Update is intended for a single recipient|^If you enjoyed this .{0,40}support my work", re.I)
NAME = re.compile(r"^((?:[^\s.!?:]+\s?){1,6}(?:\([^)]{1,60}\))?): (?=\S)")
EMOJI = re.compile(r"[\U0001F000-\U0001FAFF\u2600-\u27BF\uFE0F\u200b]")
NOT_NAMES = {"note", "update", "edit", "example", "conclusion", "question", "answer", "also", "but", "and"}

def speakable(x):
    x = EMOJI.sub("", x)
    x = re.sub(r"https?://(?:www\.)?([\w.-]+\w)[^\s?]*", lambda m: m[1], x)
    x = re.sub(r"\(\$(\S+?)/\$(\S+?)\)", r"($\1 and $\2)", x)
    x = re.sub(r"\s+", " ", x).strip()
    return x if re.search(r"[.!?:”\"’)…]$", x) else x + "."

def main(src, dst):
    h = open(src).read()
    images = []
    def image(m):
        u = re.search(r'\bsrc="([^"]+)"', m[0])
        if not u: return ""
        images.append(html.unescape(u[1]))
        return f"\n\n\x01IMG{len(images)}\x01\n\n"
    h = re.sub(r"<img\b[^>]*>", image, h, flags=re.S)
    h = re.sub(r"<(table|iframe|button|form|script|style)\b.*?</\1>", "\n\n", h, flags=re.S)
    h = re.sub(r"<h[1-4][^>]*>(.*?)</h[1-4]>", lambda m: f"\n\n\x01SEC{m[1]}\x01\n\n", h, flags=re.S)
    h = h.replace("<blockquote", "\n\n\x01Q+\x01\n\n<blockquote").replace("</blockquote>", "</blockquote>\n\n\x01Q-\x01\n\n")
    h = re.sub(r"</(p|li|figcaption|figure|div|ul|ol)>|<br ?/?>|<hr ?/?>", "\n\n", h)
    text = html.unescape(re.sub(r"<[^>]+>", "", h))
    out, section, quote, turn, skip = [], "Introduction", False, 0, False
    out.append(dict(kind="section", text=section))
    for raw in text.split("\n\n"):
        x = re.sub(r"\s+", " ", raw).strip()
        if not x: continue
        if x.startswith("\x01"):
            x = x.strip("\x01")
            if x == "Q+": quote, fresh = True, True
            elif x == "Q-": quote = False
            elif x.startswith("IMG"):
                if not skip: out.append(dict(kind="image", n=int(x[3:])))
            else:
                section = x[3:].strip(); skip = section == "Table of Contents"
                if not skip: out.append(dict(kind="section", text=section))
            continue
        if skip or DROP.search(x) or not re.search(r"\w", x): continue
        if not quote:
            out.append(dict(kind="text", voice="bf_emma", text=x, say=speakable(x))); continue
        m = NAME.match(x)
        if m and m[1].lower().strip() not in NOT_NAMES and (m[1][0].isupper() or fresh):
            turn += 1
            v = ("bm_george", "bm_fable")[turn % 2]
            name = re.sub(r"^@", "", speakable(m[1])).rstrip(".")
            out.append(dict(kind="quote", voice=v, name=name, text=x, say=speakable(x[m.end():])))
        else:
            out.append(dict(kind="quote", voice=("bm_george", "bm_fable")[turn % 2], text=x, say=speakable(x)))
        fresh = False
    json.dump(dict(images=images, pieces=out), open(dst, "w"), ensure_ascii=False, indent=1)
    print(len(images), "images;", {k: sum(p["kind"] == k for p in out) for k in ("section", "text", "quote", "image")})
    print("names:", [p["name"] for p in out if p.get("name")])

main(*sys.argv[1:])
