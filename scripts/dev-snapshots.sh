#!/bin/bash
# Renders review PNGs of the clock faces with the built app (TicMac --snapshot) into
# build/snapshots/. Every image has a fixed date and time, so it shows the same on every run.
# Build the app first, e.g. with: SKIP_DMG=1 scripts/build.sh. Options: see usage below, or run
# scripts/dev-snapshots.sh --help.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

usage() {
    cat <<'EOF'
uso: scripts/dev-snapshots.sh [--face airport|station|retro|all] [--app <TicMac.app>]
                              [--out <cartella>] [altre opzioni di TicMac --snapshot...]

Disegna i quadranti in PNG da rivedere con l'app compilata (TicMac --snapshot), a date e ore
fisse (sabato 19 dicembre 2026), in diverse dimensioni di schermo e varianti.

  --face <nome>       un solo quadrante (predefinito: all)
  --app <TicMac.app>  l'app da usare (predefinita: build/TicMac.app)
  --out <cartella>    una cartella nuova o vuota (predefinita: build/snapshots, che viene
                      sostituita)

Le altre opzioni (ad es. --scale 2) passano a ogni rendering.
EOF
}

REVIEW_DATE=2026-12-19
app="$BUILD_DIR/TicMac.app"
OUT=""
face=all
extra=()
while (($# > 0)); do
    case "$1" in
        --face)
            [[ $# -ge 2 ]] || die "--face richiede un valore (airport, station, retro o all)"
            face=$2
            shift 2
            ;;
        --app)
            [[ $# -ge 2 ]] || die "--app richiede il percorso di TicMac.app"
            app=$2
            shift 2
            ;;
        --out)
            [[ $# -ge 2 ]] || die "--out richiede una cartella"
            OUT=$2
            shift 2
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            extra+=("$1")
            shift
            ;;
    esac
done

APP_BINARY="$app/Contents/MacOS/TicMac"
[[ -x "$APP_BINARY" ]] || die "App non trovata: $app (esegui prima  SKIP_DMG=1 scripts/build.sh)"

if [[ -z "$OUT" ]]; then
    OUT="$BUILD_DIR/snapshots"
    rm -rf "$OUT"
elif [[ -d "$OUT" && -n "$(ls -A "$OUT")" ]]; then
    die "La cartella $OUT non è vuota"
fi
mkdir -p "$OUT"

# snapshot <face> <--snapshot options...>
snapshot() {
    local which=$1 errors
    shift
    errors="$(run_with_timeout 300 "$APP_BINARY" --snapshot "$OUT" --date "$REVIEW_DATE" --face "$which" "$@" \
        ${extra[@]+"${extra[@]}"} 2>&1 >/dev/null)" && return
    if grep -q -- "unknown argument: --date" <<<"$errors"; then
        die "$app non accetta --date: ricompila l'app con scripts/build.sh"
    fi
    die "Rendering non riuscito (--face $which $*): $(head -n 1 <<<"$errors")"
}

step "Quadranti: $face ($REVIEW_DATE)"
snapshot "$face" --time 09:41 --size 1470x956 --size 1440x900 --size 2560x1600 --size 3440x1440 --size 1080x1920
snapshot "$face" --time 19:05:31 --12h --seconds --size 1470x956
snapshot "$face" --time 23:59:58 --seconds --size 1920x1080
snapshot "$face" --time 00:00 --no-date --size 3440x1440
snapshot "$face" --time 19:05 --12h --size 1440x900
snapshot "$face" --time 12:15 --thumbnail --size 480x300
if [[ "$face" == "all" || "$face" == "retro" ]]; then
    snapshot retro --time 08:12 --theme light --size 1440x900
fi

count=$(find "$OUT" -name '*.png' | wc -l | tr -d ' ')
step "$count immagini in $OUT"
find "$OUT" -name '*.png' -exec basename {} \; | LC_ALL=C sort | sed 's/^/    /'
