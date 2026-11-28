#!/usr/bin/env python3
"""Builds the bundled demo library (DemoLibrary.json) from a Filmstack
library export (Settings → Export Library).

Usage: Scripts/make-demo-library.py <export.json> [output.json]

Only movies with full TMDB details are used. Personal fields (notes,
Letterboxd links, own ratings, sources) are dropped, every movie gets a new
id, and watch dates are respread, so nothing personal ships in the app.
"""
import json, random, sys, uuid
from datetime import datetime, timedelta, timezone

src = sys.argv[1]
out = sys.argv[2] if len(sys.argv) > 2 else "Filmstack/All Platforms/Movie Queue/Demo/DemoLibrary.json"
rng = random.Random(42)
movies = json.load(open(src))["movies"]

def complete(m):
    return m.get("tmdbID") and m.get("posterPath") and m.get("overview") and m.get("genres")

def iso(d):
    return d.strftime("%Y-%m-%dT%H:%M:%S.000Z")

ref = datetime(2026, 11, 28, 12, tzinfo=timezone.utc)

def clean(m, status, position=None, added=None, watched=None, rating=None):
    r = dict(m)
    r.update(id=str(uuid.UUID(int=rng.getrandbits(128), version=4)).upper(),
             userNotes="", statusRawValue=status, queuePosition=position,
             dateAdded=iso(added), createdAt=iso(added), updatedAt=iso(watched or added),
             dateWatched=iso(watched) if watched else None, userRating=rating)
    for key in ("letterboxdURLString", "source", "streamingLocation"):
        r.pop(key, None)
    return r

queued = sorted([m for m in movies if m["statusRawValue"] == "queued" and complete(m)],
                key=lambda m: m.get("queuePosition") or 0)[:36]
watched = [m for m in movies if m["statusRawValue"] == "watched" and complete(m)]
rng.shuffle(watched)
watched = watched[:40]
used = {m["tmdbID"] for m in queued + watched}
extras = [m for m in movies if complete(m) and m["tmdbID"] not in used][:40]

library, upcoming = [], {}
for i, m in enumerate(queued):
    rec = clean(m, "queued", i, ref - timedelta(days=2 * (len(queued) - i) + 1))
    library.append(rec)
    if i % 6 == 5:  # every sixth movie premieres in the coming weeks
        upcoming[rec["id"]] = 4 + 9 * (i // 6)
for i, m in enumerate(watched):
    day = ref - timedelta(days=5 + i * 11, hours=rng.randint(0, 6))
    stars = m.get("tmdbRating") or 7
    rating = max(1.0, min(5.0, round((stars / 2 + rng.choice([-0.5, 0, 0, 0.5])) * 2) / 2))
    library.append(clean(m, "watched", None, day - timedelta(days=30), day, rating))
catalog = [clean(m, "queued", None, ref) for m in extras]

json.dump({"referenceDate": iso(ref), "library": library, "catalog": catalog,
           "upcomingDayOffsets": upcoming},
          open(out, "w"), indent=1, sort_keys=True, ensure_ascii=False)
print(f"{len(library)} library + {len(catalog)} catalog movies → {out}")
