#!/usr/bin/env python3
"""Writes Scripts/demo-poster-jobs.json: one image prompt per invented demo
movie. The images are made with Image Playground: on-device through the
"Filmstack Poster" shortcut (Illustration style) for movies in ILLUSTRATED,
otherwise through "Filmstack Poster Photo" (Any Style, which uses ChatGPT). See
make-demo-posters.sh.

Usage: Scripts/make-demo-poster-jobs.py
"""
import json, os, re, sys

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from demo_movies import MOVIES, ILLUSTRATED, ILLUSTRATION_PHRASES

def slug(title):
    return re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")

def job(m):
    title, art = m[0], m[11]
    if title not in ILLUSTRATED:
        for phrase in ILLUSTRATION_PHRASES:
            art = art.replace(", " + phrase, "").replace(phrase, "")
        prompt = (f"{art}. Cinematic film still, photographic, natural light, "
                  "the main subject near the horizontal centre, calm open space above or below it, "
                  "no text, no lettering.")
        return {"name": slug(title), "look": "photo", "prompt": prompt}
    prompt = (f"{art}. Cinematic movie poster key art, the main subject near the horizontal centre, "
              "calm open space above or below it, no text, no lettering.")
    return {"name": slug(title), "look": "illustration", "prompt": prompt}

jobs = [job(m) for m in MOVIES]
out = os.path.join(here, "demo-poster-jobs.json")
json.dump(jobs, open(out, "w"), indent=1, ensure_ascii=False)
print(f"{len(jobs)} jobs → {out}")
