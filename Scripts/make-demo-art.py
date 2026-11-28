#!/usr/bin/env python3
"""Turns the square demo images in Scripts/demo-posters/ into a 2:3 poster
(with the title set in type) and a 16:9 backdrop per movie.

The poster is a 2:3 crop over the busiest part of the image. The layout
follows patterns seen across real one-sheets:

- The title sits at the bottom, the top, or (over empty space) the middle,
  wherever the art is quietest.
- Either a big title block, or small, widely tracked capitals.
- A leading "The" is often set small above the rest.
- Mostly off-white text, sometimes a strong accent from the art itself, or
  dark text over light art.
- The art darkens gently toward the title instead of sitting on a band.
- A tagline only now and then, small and tucked against the title.
- Now and then, a plain frame around the art.

Every coin toss is seeded by the movie's name, so reruns give the same
posters.

Usage: Scripts/make-demo-art.py [out-dir] [name ...]
"""
import colorsys, hashlib, os, random, re, sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageStat

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from demo_movies import MOVIES, credits

SRC = os.path.join(here, "demo-posters")
W, H = 1024, 1536
MARGIN = 72
OFF_WHITE = (245, 240, 232)
NEAR_BLACK = (22, 20, 24)

SYS = "/System/Library/Fonts"
SUP = "/System/Library/Fonts/Supplemental"

# name: (font file, face index, case, tracking, line height, serif)
STYLES = {
    "futura-bold":   (f"{SUP}/Futura.ttc", 2, "upper", 0.08, 1.0, False),
    "futura-cond":   (f"{SUP}/Futura.ttc", 4, "upper", 0.01, 0.95, False),
    "din-cond":      (f"{SUP}/DIN Condensed Bold.ttf", 0, "upper", 0.02, 0.9, False),
    "avenir-heavy":  (f"{SYS}/Avenir Next.ttc", 8, "upper", 0.0, 0.95, False),
    "avenir-thin":   (f"{SYS}/Avenir Next Condensed.ttc", 10, "upper", 0.2, 1.0, False),
    "gill-light":    (f"{SUP}/GillSans.ttc", 7, "upper", 0.2, 1.05, False),
    "gill-ultra":    (f"{SUP}/GillSans.ttc", 6, "upper", 0.0, 0.92, False),
    "gill-regular":  (f"{SUP}/GillSans.ttc", 0, "upper", 0.2, 1.05, False),
    "avenir-medium": (f"{SYS}/Avenir Next Condensed.ttc", 5, "upper", 0.2, 1.0, False),
    "didot":         (f"{SUP}/Didot.ttc", 0, "upper", 0.04, 1.0, True),
    "didot-italic":  (f"{SUP}/Didot.ttc", 1, "title", 0.0, 1.0, True),
    "bodoni":        (f"{SUP}/Bodoni 72.ttc", 0, "upper", 0.06, 1.0, True),
    "baskerville":   (f"{SUP}/Baskerville.ttc", 0, "upper", 0.06, 1.02, True),
    "baskerville-i": (f"{SUP}/Baskerville.ttc", 2, "title", 0.0, 1.0, True),
    "cochin":        (f"{SUP}/Cochin.ttc", 0, "upper", 0.06, 1.0, True),
    "trattatello":   (f"{SUP}/Trattatello.ttf", 0, "title", 0.0, 1.0, True),
    "copperplate":   (f"{SUP}/Copperplate.ttc", 2, "upper", 0.04, 1.0, True),
    "hoefler-black": (f"{SUP}/Hoefler Text.ttc", 1, "title", 0.0, 1.0, True),
    "optima":        (f"{SUP}/Optima.ttc", 0, "upper", 0.12, 1.05, False),
    "snell":         (f"{SUP}/SnellRoundhand.ttc", 2, "title", 0.0, 1.0, True),
    "rockwell":      (f"{SUP}/Rockwell.ttc", 2, "upper", 0.01, 0.98, True),
    "clarendon":     (f"{SUP}/SuperClarendon.ttc", 7, "title", 0.0, 0.98, True),
    "phosphate":     (f"{SUP}/Phosphate.ttc", 1, "upper", 0.02, 0.95, False),
    "typewriter":    (f"{SUP}/AmericanTypewriter.ttc", 5, "upper", 0.02, 1.0, True),
}

# Picked by the movie's first genre.
GENRE_STYLES = {
    "Drama":           ["didot", "baskerville", "gill-light", "optima", "futura-cond", "baskerville-i"],
    "Science Fiction": ["avenir-thin", "futura-bold", "din-cond", "gill-light"],
    "Comedy":          ["clarendon", "avenir-heavy", "futura-cond", "rockwell", "baskerville-i"],
    "Romance":         ["didot-italic", "snell", "baskerville-i", "bodoni"],
    "Action":          ["futura-cond", "din-cond", "gill-ultra", "avenir-heavy"],
    "Thriller":        ["din-cond", "futura-cond", "gill-light", "bodoni"],
    "Fantasy":         ["trattatello", "cochin", "hoefler-black"],
    "Mystery":         ["bodoni", "typewriter", "copperplate", "gill-light"],
    "Horror":          ["bodoni", "din-cond", "copperplate", "trattatello"],
    "Family":          ["rockwell", "clarendon", "avenir-heavy"],
    "Crime":           ["typewriter", "din-cond", "futura-cond"],
    "Animation":       ["clarendon", "avenir-heavy", "rockwell"],
    "Music":           ["phosphate", "futura-bold", "gill-ultra", "snell"],
    "Adventure":       ["copperplate", "futura-cond", "hoefler-black"],
    "Documentary":     ["gill-light", "optima", "futura-bold"],
    "Western":         ["rockwell", "copperplate"],
    "War":             ["copperplate", "futura-cond", "din-cond"],
}
# Styles that also work as small, widely tracked capitals.
REFINED = {"didot", "bodoni", "baskerville", "gill-light", "optima", "avenir-thin",
           "copperplate", "cochin", "futura-bold"}
# Hairline or light styles, which need more contrast to read.
THIN = {"avenir-thin", "gill-light", "optima", "didot", "bodoni"}
FRAMED_GENRES = {"Drama", "Comedy", "Family", "Romance", "Documentary"}
TAGLINE_SANS = (f"{SYS}/Avenir Next.ttc", 5)
TAGLINE_SERIF = (f"{SUP}/Baskerville.ttc", 0)


def slug(title):
    return re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")


def pixels_of(img):
    return list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())


# --- Colour ----------------------------------------------------------------

def luminance(rgb):
    def chan(c):
        c /= 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = rgb
    return 0.2126 * chan(r) + 0.7152 * chan(g) + 0.0722 * chan(b)


def ratio(a, b):
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)


def accent_hues(img, bins=12):
    """The image's vivid colours, grouped by hue: [(share, rgb)], strongest
    first. Small bright details (lanterns, neon signs) count, because each
    pixel is weighted by how vivid it is."""
    groups = [[0.0, [0, 0, 0]] for _ in range(bins)]
    total = 0.0
    for rgb in pixels_of(img.resize((96, 96))):
        h, s, v = colorsys.rgb_to_hsv(*(c / 255 for c in rgb))
        if s < 0.4 or v < 0.4:
            continue
        w = s * v
        g = groups[int(h * bins) % bins]
        g[0] += w
        for i in range(3):
            g[1][i] += rgb[i] * w
        total += w
    out = [(weight / total, tuple(round(c / weight) for c in acc))
           for weight, acc in groups if total and weight / total > 0.03]
    return sorted(out, reverse=True)


def background_of(img, region):
    area = img.crop(region).resize((96, 48))
    lums = sorted(luminance(p) for p in pixels_of(area))
    n = len(lums)
    hue, sat, _ = colorsys.rgb_to_hsv(*(c / 255 for c in ImageStat.Stat(area).median))
    return {"median": lums[n // 2], "lo": lums[int(n * 0.08)], "hi": lums[int(n * 0.92)],
            # Dark text only over clearly light, calm art (a pale sky, a
            # cream wall); light text, with shade if needed, everywhere else.
            "hue": hue, "sat": sat,
            "light_text": lums[n // 2] < 0.42 or lums[int(n * 0.08)] < 0.12}


def reads(rgb, bg, thin=False):
    """Clearly readable against the typical pixel behind the text, and still
    visible against the worst one. Thin type needs more."""
    l = luminance(rgb)
    worst = bg["hi"] if bg["light_text"] else bg["lo"]
    need, need_worst = (7.0, 3.5) if thin else (4.5, 2.5)
    return ratio(l, bg["median"]) >= need and ratio(l, worst) >= need_worst


def accent_colour(bg, accents, thin=False):
    best = None
    for share, rgb in accents:
        h, l, s = colorsys.rgb_to_hls(*(c / 255 for c in rgb))
        for step in range(48):
            l2 = min(0.92, l + step * 0.02) if bg["light_text"] else max(0.1, l - step * 0.02)
            cand = tuple(round(c * 255) for c in colorsys.hls_to_rgb(h, l2, min(s, 0.85)))
            if reads(cand, bg, thin):
                # Prefer common colours whose hue stands apart from the
                # background, and that stay vivid once they read.
                _, l3, s3 = colorsys.rgb_to_hls(*(c / 255 for c in cand))
                apart = min(abs(h - bg["hue"]), 1 - abs(h - bg["hue"])) * 2 * min(1, bg["sat"] * 2)
                score = share ** 0.35 * (0.25 + apart) * s3 * (1 - abs(l3 - 0.55))
                if best is None or score > best[0]:
                    best = (score, cand)
                break
    return best[1] if best and best[0] > 0.05 else None


# --- Composition -----------------------------------------------------------

def trim(square):
    """The image without a plain white or black border, if the generator
    added one, as a square."""
    img = square.convert("RGB")
    corner = img.getpixel((2, 2))
    if sum(corner) > 700 or sum(corner) < 45:
        diff = ImageChops.difference(img, Image.new("RGB", img.size, corner)).convert("L")
        box = diff.point(lambda v: 255 if v > 24 else 0).getbbox()
        if box and (box[2] - box[0]) * (box[3] - box[1]) < 0.97 * img.width * img.height:
            img = img.crop(box)
            side = min(img.size)
            left, top = (img.width - side) // 2, (img.height - side) // 2
            img = img.crop((left, top, left + side, top + side))
    return img.resize((1024, 1024), Image.LANCZOS)


def crop_to_poster(sq):
    """The 2:3 window over the busiest part of the square image, nudged
    toward the centre, scaled up to the poster size."""
    edges = sq.convert("L").filter(ImageFilter.FIND_EDGES).resize((256, 64))
    cols = [sum(edges.getpixel((x, y)) for y in range(64)) for x in range(256)]
    win = round(256 * 2 / 3)
    best, best_x = None, 0
    for x in range(0, 256 - win + 1):
        energy = sum(cols[x:x + win])
        bias = 1 - 0.35 * abs(x - (256 - win) / 2) / ((256 - win) / 2)
        if best is None or energy * bias > best:
            best, best_x = energy * bias, x
    left = round(best_x / 256 * sq.width)
    w = round(sq.width * 2 / 3)
    return sq.crop((left, 0, left + w, sq.height)).resize((W, H), Image.LANCZOS)


def busyness(img, top, bottom):
    """How much fine detail a horizontal zone has, where a title would sit.
    Smooth gradients (a sky, a dark wall) count as calm; texture, faces and
    small objects count as busy."""
    area = img.crop((int(W * 0.08), int(top), int(W * 0.92), int(bottom))).convert("L").resize((320, 160))
    smooth = area.filter(ImageFilter.GaussianBlur(8))
    return ImageStat.Stat(ImageChops.difference(area, smooth)).mean[0]


def text_width(draw, text, font, tracking):
    return sum(draw.textlength(ch, font=font) for ch in text) + tracking * (len(text) - 1)


def splits(words, max_lines):
    yield [" ".join(words)]
    if max_lines >= 2:
        for i in range(1, len(words)):
            yield [" ".join(words[:i]), " ".join(words[i:])]
    if max_lines >= 3 and len(words) >= 3:
        for i in range(1, len(words) - 1):
            for j in range(i + 1, len(words)):
                yield [" ".join(words[:i]), " ".join(words[i:j]), " ".join(words[j:])]


def font(path, index, size):
    return ImageFont.truetype(path, size, index=index)


# A row is ([(text, font, tracking), ...], height): segments set side by side.

def row(text, f, tracking, height):
    return ([(text, f, tracking)], height)


def row_width(draw, segments):
    gap = segments[0][1].size * 0.45
    return sum(text_width(draw, t, f, tr) for t, f, tr in segments) + gap * (len(segments) - 1)


def largest_size(draw, lines, path, index, tracking, max_w, max_h, lh, max_size):
    lo, hi = 12, max_size
    while lo < hi:
        size = (lo + hi + 1) // 2
        f = font(path, index, size)
        fits = (all(text_width(draw, l, f, size * tracking) <= max_w for l in lines)
                and size * lh * len(lines) <= max_h)
        lo, hi = (size, hi) if fits else (lo, size - 1)
    return lo


def fit_lines(draw, words, style, max_w, max_h, max_size, tracking, max_lines):
    """Rows that set the words biggest within the box."""
    path, index, _, _, lh, _ = STYLES[style]
    best = None
    for lines in splits(words, max_lines):
        size = largest_size(draw, lines, path, index, tracking, max_w, max_h, lh, max_size)
        # Fewer lines read better, as long as the type stays big.
        score = size * (1 - 0.08 * (len(lines) - 1))
        if best is None or score > best[0]:
            best = (score, lines, size)
    _, lines, size = best
    f = font(path, index, size)
    return [row(l, f, size * tracking, size * lh) for l in lines]


CONNECTORS = {"of", "the", "at", "to", "for", "in", "and", "&", "a", "on"}


def connector_rows(draw, words, style, max_w, max_h):
    """MIDNIGHT / at the / PAPER MILL: the small words between the big ones
    set small on their own line, as on many one-sheets. None if the title
    has no connector in the middle, or the big words don't fit."""
    path, index, _, track, lh, _ = STYLES[style]
    groups, current, small = [], [], None
    for w in words:
        is_small = w.lower() in CONNECTORS
        if current and is_small != small:
            groups.append((small, current))
            current = []
        current.append(w)
        small = is_small
    groups.append((small, current))
    if not any(sm for sm, _ in groups[1:-1]) and not (len(groups) > 1 and groups[0][0]):
        return None
    big = [" ".join(g) for sm, g in groups if not sm]
    n_small = sum(1 for sm, _ in groups if sm)
    # Small lines take about 0.45 of a big line's height.
    size = largest_size(draw, big, path, index, track, max_w,
                        max_h / (len(big) + 0.45 * n_small) * len(big), lh, 240)
    if size < 70:
        return None
    big_f = font(path, index, size)
    small_f = font(path, index, max(22, round(size * 0.34)))
    rows = []
    for sm, g in groups:
        text = " ".join(g)
        if sm:
            rows.append(row(text.lower() if text.isupper() and not STYLES[style][5] else text,
                            small_f, small_f.size * 0.12, small_f.size * 1.3))
        else:
            rows.append(row(text, big_f, size * track, size * lh))
    return rows


# Lighter companions for mixed-weight titles (first line heavy, rest light).
LIGHT_FACE = {
    "futura-bold": (f"{SUP}/Futura.ttc", 0), "futura-cond": (f"{SUP}/Futura.ttc", 3),
    "gill-ultra": (f"{SUP}/GillSans.ttc", 0), "avenir-heavy": (f"{SYS}/Avenir Next.ttc", 7),
    "din-cond": (f"{SYS}/Avenir Next Condensed.ttc", 7),
}
HEAVY = {"futura-bold", "futura-cond", "din-cond", "avenir-heavy", "gill-ultra", "phosphate"}
BOXABLE = HEAVY | {"rockwell", "clarendon", "typewriter", "copperplate"}


def draw_rows(mask, rows, y0, align, left, outline=0):
    """Draws rows onto a mask, returns the block's bottom. With `outline`,
    only the letters' outlines, that many pixels wide."""
    d = ImageDraw.Draw(mask)
    y = y0
    for segments, height in rows:
        w = row_width(d, segments)
        x = left if align == "left" else (W - w) / 2
        ascent = max(f.getmetrics()[0] for _, f, _ in segments)
        gap = segments[0][1].size * 0.45
        for text, f, tracking in segments:
            ty = y + (height - ascent) / 2 + (ascent - f.getmetrics()[0])
            for ch in text:
                if outline:
                    d.text((x, ty), ch, font=f, fill=0, stroke_width=outline, stroke_fill=255)
                else:
                    d.text((x, ty), ch, font=f, fill=255)
                x += d.textlength(ch, font=f) + tracking
            x += gap - tracking
        y += height
    return y


def scrim(img, centre, reach, strength, colour=(6, 6, 10)):
    """Darkens the art gently around `centre` (a y position), fading out over
    `reach` pixels, the way posters settle a title into the art."""
    grad = Image.new("L", (1, H))
    for y in range(H):
        t = max(0.0, 1 - abs(y - centre) / reach)
        grad.putpixel((0, y), round(255 * strength * t ** 1.4))
    return Image.composite(Image.new("RGB", (W, H), colour), img, grad.resize((W, H)))


def apply_text(img, mask, colour, glow, shadow=True):
    light = luminance(colour) > 0.35
    if shadow:
        soft = mask.filter(ImageFilter.GaussianBlur(glow)).point(lambda v: v * (0.45 if light else 0.15))
        img = Image.composite(Image.new("RGB", (W, H), (0, 0, 0) if light else (255, 255, 255)), img, soft)
    return Image.composite(Image.new("RGB", (W, H), colour), img, mask)


def settle_small_print(img, mask):
    """Colour for small print (credits, names) over the art, with a little
    shade or light behind it so it reads."""
    box = mask.getbbox()
    if not box:
        return img, OFF_WHITE
    centre = (box[1] + box[3]) / 2
    bg = background_of(img, box)
    if bg["light_text"]:
        img = scrim(img, centre, max(120, (box[3] - box[1]) * 1.6), 0.4)
        return img, (232, 228, 220)
    img = scrim(img, centre, max(120, (box[3] - box[1]) * 1.6), 0.45, colour=(250, 246, 238))
    return img, (34, 32, 36)


# --- Billing ---------------------------------------------------------------

BILL_FACE = f"{SYS}/Avenir Next Condensed.ttc"
BILL_ROLE, BILL_NAME = 7, 2     # Regular, Demi Bold


def billing_rows(draw, title, people, max_w):
    """The block of small credits at the foot of a one-sheet."""
    def names(xs):
        return "  ".join(x.upper() for x in xs)
    lines = [
        [("role", f"{people['studio'].upper()} PRESENTS"), ("role", "A"),
         ("name", people["director"].upper()), ("role", "FILM"),
         ("name", names(people["cast"][:4])), ("name", f"“{title.upper()}”")],
        [("role", "CASTING BY"), ("name", people["casting"].upper()),
         ("role", "MUSIC BY"), ("name", people["music"].upper()),
         ("role", "COSTUME DESIGNER"), ("name", people["costume_designer"].upper()),
         ("role", "EDITED BY"), ("name", people["editor"].upper()),
         ("role", "PRODUCTION DESIGNER"), ("name", people["production_designer"].upper())],
        [("role", "DIRECTOR OF PHOTOGRAPHY"), ("name", people["cinematography"].upper()),
         ("role", "EXECUTIVE PRODUCERS"), ("name", names(people["executive_producers"])),
         ("role", "PRODUCED BY"), ("name", names(people["producers"])),
         ("role", "WRITTEN BY"), ("name", names(people["writers"])),
         ("role", "DIRECTED BY"), ("name", people["director"].upper())],
    ]
    rows = []
    for parts in lines:
        size = 21
        while size > 10:
            segs = [(t, font(BILL_FACE, BILL_ROLE if k == "role" else BILL_NAME, size), size * 0.03)
                    for k, t in parts]
            if row_width(draw, segs) <= max_w:
                break
            size -= 1
        rows.append((segs, size * 1.3))
    return rows


# --- Poster ----------------------------------------------------------------

def poster(square, movie, name):
    title, year, genres, tagline = movie[0], movie[1], movie[2], movie[8]
    people = credits(title)
    rng = random.Random(int(hashlib.md5(name.encode()).hexdigest(), 16))
    sq = trim(square)
    img = crop_to_poster(sq)
    probe = ImageDraw.Draw(img)

    style = rng.choice(GENRE_STYLES.get(genres[0], GENRE_STYLES["Drama"]))
    path, index, case, track, lh, serif = STYLES[style]
    refined = style in REFINED and rng.random() < 0.4
    framed = genres[0] in FRAMED_GENRES and rng.random() < 0.15
    frame = 34 if framed else 0
    align = "left" if not serif and not refined and rng.random() < 0.2 else "center"
    max_w = W - 2 * MARGIN - 2 * frame

    # Small print at the foot: the billing block, and sometimes a release line.
    bill = billing_rows(probe, title, people, max_w) if rng.random() < 0.7 else []
    release = []
    if bill and rng.random() < 0.5:
        text = rng.choice(("ONLY IN CINEMAS", f"IN CINEMAS {year}", "COMING SOON"))
        rf = font(f"{SUP}/Futura.ttc", 0, 24)
        release = [row(text, rf, 24 * 0.25, 24 * 1.6)]
    foot_h = sum(r[1] for r in bill) + sum(r[1] for r in release)
    foot_top = H - frame - 44 - foot_h

    # Zones in order of preference: calmest first, the middle only over
    # really empty space, and a coin toss when top and bottom are as calm.
    bottom_end = (foot_top - 20) / H if bill else 0.96
    zones = {"top": busyness(img, H * 0.04, H * 0.32),
             "middle": busyness(img, H * 0.38, H * 0.62),
             "bottom": busyness(img, H * (bottom_end - 0.28), H * bottom_end)}
    order = sorted(("top", "bottom"), key=zones.get)
    if abs(zones["top"] - zones["bottom"]) < 0.15 * max(zones["top"], zones["bottom"]):
        order = ["bottom", "top"] if rng.random() < 0.6 else ["top", "bottom"]
    if zones["middle"] < 0.6 * min(zones["top"], zones["bottom"]):
        order.insert(0, "middle")
    else:
        order.append("middle")
    # Small tracked capitals only work over calm art.
    if refined and zones[order[0]] > 12:
        refined = False

    # Title treatment.
    text = title.upper() if case == "upper" or refined else title
    words = text.split()
    max_h = H * 0.3
    rows, treatment = None, "plain"
    roll = rng.random()
    if not refined and roll < 0.45:
        rows = connector_rows(probe, words, style, max_w, max_h)
        if rows:
            treatment = "connectors"
    if rows is None:
        if refined:
            # Hairline faces vanish at this size; use the family's regular weight.
            style = {"avenir-thin": "avenir-medium", "gill-light": "gill-regular"}.get(style, style)
            tracking = rng.choice((0.3, 0.4, 0.5))
            rows = fit_lines(probe, words, style, max_w * 0.72, H * 0.12, 64, tracking, 2)
        else:
            small_the = words[0].lower() == "the" and len(words) > 1 and rng.random() < 0.6
            body = words[1:] if small_the else words
            pick_t = rng.random()
            if style in BOXABLE and pick_t < 0.14:
                treatment = "box"
                rows = fit_lines(probe, body, style, max_w * 0.86, max_h * 0.8, 200, track, 3)
            elif style in LIGHT_FACE and pick_t < 0.42 and len(body) > 1:
                treatment = "mixed"
                rows = fit_lines(probe, body, style, max_w, max_h, 240, track, 3)
                if len(rows) > 1:
                    lpath, lindex = LIGHT_FACE[style]
                    rows = [rows[0]] + [row(r[0][0][0], font(lpath, lindex, r[0][0][1].size),
                                            r[0][0][2], r[1]) for r in rows[1:]]
                else:
                    treatment = "plain"
            else:
                rows = fit_lines(probe, body, style, max_w, max_h, 240, track, 3)
            if small_the:
                main = rows[0][0][0][1]
                f = font(path, index, max(22, round(main.size * 0.32)))
                rows.insert(0, row(words[0], f, f.size * 0.12, f.size * 1.15))
    thin = refined or style in THIN or treatment == "outline"
    outline = max(3, round(rows[-1][0][0][1].size * 0.045)) if treatment == "outline" else 0

    # A tagline now and then, tucked under the title.
    tag_rows = []
    if treatment != "box" and rng.random() < 0.3:
        tpath, tindex = TAGLINE_SERIF if serif else TAGLINE_SANS
        size = 26
        tf = font(tpath, tindex, size)
        while text_width(probe, tagline.upper(), tf, size * 0.18) > max_w and size > 14:
            size -= 1
            tf = font(tpath, tindex, size)
        tag_rows = [row(tagline.upper(), tf, size * 0.18, size * 2.2)]

    block_h = sum(r[1] for r in rows) + sum(r[1] for r in tag_rows)
    top_edge = H * 0.065 + frame
    bottom_edge = (H - foot_top + 34) if bill else H * 0.065 + frame

    def layout(place):
        y0 = {"top": top_edge, "middle": (H - block_h) / 2, "bottom": H - bottom_edge - block_h}[place]
        mask = Image.new("L", (W, H))
        bottom = draw_rows(mask, rows, y0, align, MARGIN + frame, outline)
        draw_rows(mask, tag_rows, bottom, align, MARGIN + frame)
        region = mask.getbbox() or (0, 0, W, H)
        return mask, region, (region[1] + region[3]) / 2, place

    accents = accent_hues(sq)

    if treatment == "box":
        # The title on a solid band of the art's strongest colour.
        mask, region, centre, place = layout(order[0])
        h, l, s = colorsys.rgb_to_hls(*(c / 255 for c in (accents[0][1] if accents else (200, 40, 40))))
        box_col = tuple(round(c * 255) for c in colorsys.hls_to_rgb(h, 0.48, max(s, 0.6)))
        colour = max((OFF_WHITE, NEAR_BLACK), key=lambda c: ratio(luminance(c), luminance(box_col)))
        pad_x, pad_y = rows[-1][0][0][1].size * 0.3, rows[-1][0][0][1].size * 0.12
        ImageDraw.Draw(img).rectangle((region[0] - pad_x, region[1] - pad_y,
                                       region[2] + pad_x, region[3] + pad_y), fill=box_col)
        img = apply_text(img, mask, colour, glow=0, shadow=False)
    else:
        # Colour: off-white or an accent from the art over dark art; dark
        # text over light art.
        want_accent = rng.random() < 0.45

        def pick(bg, busy):
            # Over detailed art, plain off-white or black reads best.
            if busy and not bg["light_text"]:
                return None   # busy light art: darken it and use light type instead
            candidate = accent_colour(bg, accents, thin) if want_accent and not busy else None
            neutral = OFF_WHITE if bg["light_text"] else NEAR_BLACK
            return candidate or (neutral if reads(neutral, bg, thin) else None)

        # First choice: a zone where the title reads on the art as it is.
        colour = None
        for place in order:
            busy = zones[place] > 14
            mask, region, centre, place = layout(place)
            bg = background_of(img, region)
            colour = pick(bg, busy)
            if colour:
                break
        # Otherwise the preferred zone, settled in with a gradient.
        if colour is None:
            busy = zones[order[0]] > 14
            mask, region, centre, place = layout(order[0])
            for strength in (0.3, 0.45, 0.6, 0.75):
                work = scrim(img, centre, H * 0.42, strength)
                bg = background_of(work, region)
                colour = pick(bg, busy) if bg["light_text"] else None
                if colour:
                    img = work
                    break
        if colour is None:
            img, colour = scrim(img, centre, H * 0.42, 0.8), OFF_WHITE
        elif bg["light_text"]:
            # Light text always gets a touch of shade under it.
            img = scrim(img, centre, H * 0.38, 0.45 if busy else 0.22)
        else:
            # Dark text gets the opposite: the art softly lightens behind it.
            img = scrim(img, centre, H * 0.3, 0.65 if busy else 0.4, colour=(250, 246, 238))
        img = apply_text(img, mask, colour, glow=10)

    # Billing block and release line at the foot.
    if bill:
        foot = Image.new("L", (W, H))
        y = draw_rows(foot, bill, foot_top, "center", MARGIN + frame)
        draw_rows(foot, release, y + 6, "center", MARGIN + frame)
        img, small_colour = settle_small_print(img, foot)
        img = apply_text(img, foot, small_colour, glow=4)

    # Sometimes the leading cast's names across the top.
    if place != "top" and rng.random() < 0.4:
        nf = font(*TAGLINE_SANS, 24)
        names_row = ([(n.upper(), nf, 24 * 0.18) for n in people["cast"][:3]], 24 * 1.5)
        if row_width(probe, names_row[0]) <= max_w:
            top = Image.new("L", (W, H))
            draw_rows(top, [names_row], H * 0.035 + frame, "center", MARGIN + frame)
            img, small_colour = settle_small_print(img, top)
            img = apply_text(img, top, small_colour, glow=5)

    if framed:
        h, l, s = colorsys.rgb_to_hls(*(c / 255 for c in (accents[0][1] if accents else (240, 233, 220))))
        frame_col = tuple(round(c * 255) for c in colorsys.hls_to_rgb(h, 0.9, min(s, 0.35)))
        d = ImageDraw.Draw(img)
        for i in range(frame):
            d.rectangle((i, i, W - 1 - i, H - 1 - i), outline=frame_col)
        d.rectangle((frame, frame, W - 1 - frame, H - 1 - frame), outline=tuple(max(0, c - 40) for c in frame_col))
    return img


def backdrop(square, centre=0.5):
    """A 16:9 band from the square image. `centre` is where the band sits,
    0 at the top and 1 at the bottom."""
    sq = trim(square)
    h = 576
    y = round((1024 - h) * centre)
    return sq.crop((0, y, 1024, y + h))


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "demo-art")
    only = set(sys.argv[2:])
    os.makedirs(out, exist_ok=True)
    for m in MOVIES:
        name = slug(m[0])
        if only and name not in only:
            continue
        src = os.path.join(SRC, name + ".png")
        if not os.path.exists(src):
            # A stand-in kept while the photographic image is still to come.
            src = os.path.join(SRC, name + ".illustrated.png")
        if not os.path.exists(src):
            print(f"skip  {name} (no image)")
            continue
        img = Image.open(src)
        poster(img, m, name).save(os.path.join(out, f"{name}-poster.jpg"), quality=88)
        backdrop(img).save(os.path.join(out, f"{name}-backdrop.jpg"), quality=85)
        print(f"made  {name}")


if __name__ == "__main__":
    main()
