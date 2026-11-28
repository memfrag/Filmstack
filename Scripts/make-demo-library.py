#!/usr/bin/env python3
"""Builds the bundled demo library (DemoLibrary.json) and copies the demo art
into the app.

Everything comes from demo_movies.py: invented movies, invented people (from
credits()) and posters/backdrops made by make-demo-art.py. No real films,
people, TMDB ids, IMDb ids or streaming providers ship in demo mode.

Usage: Scripts/make-demo-library.py
"""
import hashlib, os, random, re, sys, uuid
import json
from datetime import datetime, timedelta, timezone
from PIL import Image

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from demo_movies import MOVIES, credits

root = os.path.dirname(here)
demo_dir = os.path.join(root, "Filmstack/All Platforms/Movie Queue/Demo")
out = os.path.join(demo_dir, "DemoLibrary.json")
art_out = os.path.join(demo_dir, "Art")
art_in = os.path.join(here, "demo-art")

# Demo movies use ids far above TMDB's, so they never clash with real movies.
# Keep in sync with DemoLibrary.firstMovieID.
FIRST_ID = 900_000_000
QUEUE, WATCHED = 24, 24   # then the rest is the catalog

rng = random.Random(42)
ref = datetime(2026, 11, 28, 12, tzinfo=timezone.utc)


def slug(title):
    return re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")


def iso(d):
    return d.strftime("%Y-%m-%dT%H:%M:%S.000Z")


def release_date(title, year):
    seed = int(hashlib.md5(title.encode()).hexdigest(), 16)
    day = datetime(year, 1, 1, tzinfo=timezone.utc) + timedelta(days=seed % 360)
    return min(day, ref - timedelta(days=20)) if year <= ref.year else day


def record(i, m, status, position=None, added=None, watched=None, rating=None):
    title, year, genres, minutes, score, cert, country, lang, tagline, overview, keywords, _ = m
    people = credits(title)
    name = slug(title)
    return {
        "id": str(uuid.UUID(int=rng.getrandbits(128), version=4)).upper(),
        "tmdbID": FIRST_ID + i,
        "title": title,
        "originalTitle": title,
        "releaseDate": iso(release_date(title, year)),
        "releaseYear": year,
        "overview": overview,
        "posterPath": f"/demo-{name}-poster.jpg",
        "backdropPath": f"/demo-{name}-backdrop.jpg",
        "runtimeMinutes": minutes,
        "genres": genres,
        "director": people["director"],
        "cast": people["cast"][:6],
        "tmdbRating": score,
        "moodTags": [],
        "keywords": keywords,
        "tagline": tagline,
        "certification": cert,
        "originalLanguage": lang,
        "countries": [country],
        "contextFetchedAt": iso(ref),
        "watchProviders": [],
        "userNotes": "",
        "userRating": rating,
        "statusRawValue": status,
        "queuePosition": position,
        "dateAdded": iso(added),
        "createdAt": iso(added),
        "updatedAt": iso(watched or added),
        "dateWatched": iso(watched) if watched else None,
    }


library, catalog, upcoming = [], [], {}
for i, m in enumerate(MOVIES):
    if i < QUEUE:
        rec = record(i, m, "queued", i, ref - timedelta(days=2 * (QUEUE - i) + 1))
        if m[1] > ref.year:  # next year's films premiere in the coming weeks
            upcoming[rec["id"]] = 4 + 9 * len(upcoming)
        library.append(rec)
    elif i < QUEUE + WATCHED:
        n = i - QUEUE
        day = ref - timedelta(days=5 + n * 13, hours=rng.randint(0, 6))
        rating = max(1.0, min(5.0, round((m[4] / 2 + rng.choice([-0.5, 0, 0, 0.5])) * 2) / 2))
        library.append(record(i, m, "watched", None, day - timedelta(days=30), day, rating))
    else:
        catalog.append(record(i, m, "queued", None, ref))

json.dump({"referenceDate": iso(ref), "library": library, "catalog": catalog,
           "upcomingDayOffsets": upcoming},
          open(out, "w"), indent=1, sort_keys=True, ensure_ascii=False)
print(f"{len(library)} library + {len(catalog)} catalog movies → {out}")

# Art: smaller copies of make-demo-art.py's output.
os.makedirs(art_out, exist_ok=True)
for m in MOVIES:
    name = slug(m[0])
    for kind, size in (("poster", (600, 900)), ("backdrop", (1024, 576))):
        src = os.path.join(art_in, f"{name}-{kind}.jpg")
        img = Image.open(src).convert("RGB")
        if img.size != size:
            img = img.resize(size, Image.LANCZOS)
        img.save(os.path.join(art_out, f"demo-{name}-{kind}.jpg"), quality=80, optimize=True, progressive=True)
print(f"{len(MOVIES) * 2} images → {art_out}")
