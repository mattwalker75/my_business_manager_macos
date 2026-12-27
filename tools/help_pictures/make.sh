#!/bin/bash
# Makes the pictures of the pages' help (Help/pictures) again, from the app itself.
#
# Usage: tools/help_pictures/make.sh [name ...]     (from the top of the repository, after `swift build`)
#        With names, only those pictures are made again ("ledger", "reports" …).
#
# What it does: for each picture it starts the debug build on a scratch home with the app's EXAMPLE data (a
# made-up business, Harbor Lane Studio LLC), never your own; lets it draw its own window into a PNG file
# (MBM_SNAP) and quit; then cuts out the part the help shows. A window of the app flashes up on the screen
# for a few seconds each time; that is expected. It takes about two minutes.
#
# A picture shows only the app: never a word or a path from this Mac. That is why there is no picture of
# Settings (it names the data folder, which here is a scratch folder) and none of Logins & Secrets.
#
# Which page shows which picture, and the sentence under it, is in Sources/MyBusinessManagerCore/PageHelp.swift
# (`PageHelp.table`). A test fails when a picture named there is missing here, or one here is not used.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
app="$(cd "$repo" && swift build --show-bin-path)/MyBusinessManager"
out="$repo/Help/pictures"
[[ -x "$app" ]] || { echo "Build the app first: swift build" >&2; exit 1; }
mkdir -p "$out"

work="$(mktemp -d "${TMPDIR:-/tmp}/mbm-help-pictures.XXXXXX")"
trap 'rm -rf "$work"' EXIT
swiftc -O "$here/crop.swift" -o "$work/crop"

only=("$@")
wanted() { [[ ${#only[@]} -eq 0 ]] && return 0; local n; for n in "${only[@]}"; do [[ "$n" == "$1" ]] && return 0; done; return 1; }

business="Harbor Lane Studio LLC"
# the size the pages are drawn at: wide enough that every page's own buttons keep their words, and no taller
# than the window's smallest height allows (less empty glass under a short list)
W=1240; H=700
# where the page begins, to the right of the menu (points)
PAGE_X=252
# a picture is kept this wide at most (pixels), as a JPEG: the frosted glass makes a PNG five times the size
WIDE=1600; QUALITY=82

# take <name> <page key> [VAR=value ...]: one run of the app that draws its windows into $work/raw/<name>
take() {
    local name=$1 page=$2; shift; shift
    mkdir -p "$work/raw/$name"
    env MBM_HOME="$work/home" MBM_DATA="$work/data" MBM_SAMPLE=1 MBM_OPEN="$business" MBM_PAGE="$page" MBM_WINDOW="${W}x${H}" MBM_THEME=light \
        MBM_CONFIRM=yes MBM_SNAP="$work/raw/$name" "$@" "$app" > "$work/run.log" 2>&1 &
    local pid=$! n=0
    while kill -0 $pid 2>/dev/null && [[ $n -lt 100 ]]; do sleep 0.2; n=$((n + 1)); done
    if kill -0 $pid 2>/dev/null; then kill $pid; echo "The app was still open after 20 seconds while making \"$name\" and was stopped." >&2; exit 1; fi
}
# the picture of the main window (the first drawn) or of the sheet over it (the last drawn) in the run <name>
window() { ls "$work/raw/$1/"*.png | head -1; }
sheet() { ls "$work/raw/$1/"*.png | tail -1; }
crop() { "$work/crop" "$@" > /dev/null; }
# keep <a .png> <name>: into Help/pictures as <name>.jpg, no wider than $WIDE
keep() {
    local wide; wide=$(sips -g pixelWidth "$1" | awk '/pixelWidth/ {print $2}')
    if [[ $wide -gt $WIDE ]]; then sips --resampleWidth $WIDE -s format jpeg -s formatOptions $QUALITY "$1" --out "$out/$2.jpg" > /dev/null
    else sips -s format jpeg -s formatOptions $QUALITY "$1" --out "$out/$2.jpg" > /dev/null; fi
}

# page <name> <height, 0 = all of it> <page key> [VAR=value ...]: the page without the menu beside it
page() {
    local name=$1 tall=$2; shift; shift
    wanted "$name" || return 0
    echo "$name"
    take "$name" "$@"
    crop "$(window "$name")" "$work/$name.png" $PAGE_X 0 0 "$tall"
    keep "$work/$name.png" "$name"
}

# the whole window, menu and all: the one picture that shows where everything is
if wanted the-window; then
    echo "the-window"
    take the-window dashboard MBM_WINDOW=1180x760
    keep "$(window the-window)" the-window
fi

page notes 0 notes "MBM_ERRAND=focus|9"                    # the example note with the most in it, open in the editor
page meeting-minutes 0 meeting-minutes "MBM_ERRAND=focus|1"
page documents 0 documents
page lists 0 lists
page ledger 0 ledger
page invoices 0 invoices
page budget 0 budget
page reports 0 reports
page forecast 0 forecast
page checkup 0 checkup
page tax-tools 470 tax-tools
page business-info 0 business-info
page calendar 0 calendar
page search 0 search "MBM_ERRAND=find|Dockside"

# the review of a bank statement: a sheet over the Ledger, opened by reading a made-up statement
if wanted statement-review; then
    echo "statement-review"
    statement="$work/December statement.csv"
    printf 'Date,Description,Amount\n12/22/2026,BLUE DOOR PRINT 4471,-180.00\n12/23/2026,COASTAL FIBER INTERNET,-89.00\n12/24/2026,PINECREST DENTAL ACH,3481.50\n12/24/2026,HARBOR COFFEE 0412,-14.75\n12/26/2026,FIGMA TEAM PLAN,-45.00\n12/27/2026,NORTHSIDE HARDWARE 2291,-62.40\n' > "$statement"
    take statement-review ledger "MBM_STATEMENT=$statement"
    [[ "$(window statement-review)" != "$(sheet statement-review)" ]] || { echo "The statement's review did not open." >&2; exit 1; }
    keep "$(sheet statement-review)" statement-review
fi

echo "Done: $(ls "$out" | wc -l | tr -d ' ') pictures in Help/pictures ($(du -sh "$out" | cut -f1))"
