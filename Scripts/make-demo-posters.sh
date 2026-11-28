#!/bin/zsh
# Makes the demo-mode poster art with Image Playground, through two Shortcuts
# shortcuts (text in → generated image out):
#   "Filmstack Poster"       Illustration style, on-device
#   "Filmstack Poster Photo" Any Style ("cinematic film still"), via ChatGPT
# Each job's "look" picks the shortcut.
# Reads Scripts/demo-poster-jobs.json and writes Scripts/demo-posters/<name>.png.
# Posters that already exist are skipped, so a rerun only fills the gaps.
#
# Usage: Scripts/make-demo-posters.sh [name ...]   (no names = all of them)
set -u
cd "$(dirname "$0")"
mkdir -p demo-posters
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

python3 -c '
import json, sys
wanted = set(sys.argv[1:])
for job in json.load(open("demo-poster-jobs.json")):
    if not wanted or job["name"] in wanted:
        print(job["name"] + "\t" + job["look"] + "\t" + job["prompt"])
' "$@" | while IFS=$'\t' read -r name look prompt; do
    out="demo-posters/$name.png"
    [[ -e $out ]] && { echo "skip  $name"; continue; }
    shortcut="Filmstack Poster"
    [[ $look == photo ]] && shortcut="Filmstack Poster Photo"
    print -rn -- "$prompt" > "$tmp/prompt.txt"
    if shortcuts run "$shortcut" -i "$tmp/prompt.txt" -o "$tmp/out" </dev/null 2>"$tmp/err"; then
        # Keep whatever image type the shortcut returns, saved as PNG.
        sips -s format png "$tmp/out" --out "$out" >/dev/null 2>&1 && echo "made  $name ($look)" || echo "FAIL  $name (not an image)"
    else
        echo "FAIL  $name: $(head -c 300 "$tmp/err")"
    fi
done
