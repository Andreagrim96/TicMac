#!/bin/bash
# Smoke test of a TicMac build: one PASS/FAIL line per check, exit status 1 if any check fails.
# Options: see usage below, or run scripts/smoke-test.sh --help.
#
# Checks: a) universal executables, b) code signature, c) the embedded screen saver (thumbnails;
# it loads, draws and stops), d) every face renders (the set of dev-snapshots.sh), e) the wallpaper
# windows (TicMac --selftest-wallpaper), f) the DMG holds this very build, g) nothing changed in
# the user's Library. The wallpaper check shows TicMac's desktop window for about 3 seconds;
# nothing is installed or saved.
set -uo pipefail
# shellcheck source-path=SCRIPTDIR source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

usage() {
    cat <<'EOF'
uso: scripts/smoke-test.sh [--app <TicMac.app>] [--dmg <TicMac.dmg> | --no-dmg]

Controlla una build di TicMac: architetture, firma, salvaschermo, quadranti, sfondo, DMG e che la
Libreria dell'utente resti intatta. Stampa una riga PASS/FAIL per controllo ed esce con codice 1
se un controllo non passa. Durante il controllo dello sfondo l'orologio compare sulla scrivania
per circa 3 secondi.

  --app <TicMac.app>  l'app da controllare (predefinita: build/TicMac.app)
  --dmg <TicMac.dmg>  il DMG da controllare, che deve contenere proprio quell'app
                      (predefinito: dist/TicMac-<versione>.dmg)
  --no-dmg            salta il controllo del DMG; serve dopo  SKIP_DMG=1 scripts/build.sh,
                      che non aggiorna dist/
EOF
}

app="$BUILD_DIR/TicMac.app"
dmg="$ROOT/dist/TicMac-$(project_version).dmg"
while (($# > 0)); do
    case "$1" in
        --app)
            [[ $# -ge 2 ]] || die "--app richiede il percorso di TicMac.app (vedi --help)"
            app=$2
            shift 2
            ;;
        --dmg)
            [[ $# -ge 2 ]] || die "--dmg richiede il percorso del DMG (vedi --help)"
            dmg=$2
            shift 2
            ;;
        --no-dmg)
            dmg=""
            shift
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *) die "Opzione sconosciuta: $1 (vedi --help)" ;;
    esac
done
[[ -d "$app" ]] || die "App non trovata: $app (esegui prima scripts/build.sh)"
SDK="$(xcrun --show-sdk-path)" || die "SDK di macOS non trovato: installa i Command Line Tools"

if [[ -t 1 ]]; then GREEN=$'\033[32m'; else GREEN=""; fi
failures=0
pass() { printf '%sPASS%s  %s\n' "$GREEN" "$RESET" "$*"; }
fail() {
    printf '%sFAIL%s  %s\n' "$RED" "$RESET" "$*"
    failures=$((failures + 1))
}

WORK="$(mktemp -d -t ticmac-smoke)" || die "Impossibile creare una cartella temporanea"
MOUNTED=""
cleanup() {
    if [[ -n "$MOUNTED" ]]; then
        hdiutil detach -quiet -force "$MOUNTED" >/dev/null 2>&1
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

# build_helper <name> <arch>: compiles the test helper scripts/<name>.swift to $WORK/<name>-<arch>.
build_helper() {
    swiftc -swift-version 5 -sdk "$SDK" -target "$2-apple-macos14.0" "$ROOT/scripts/$1.swift" -o "$WORK/$1-$2"
}

# rosetta_available: true when Intel code can run here (Apple silicon with Rosetta installed).
rosetta_available() {
    [[ "$(uname -m)" == arm64 ]] && arch -x86_64 /usr/bin/true 2>/dev/null
}

# inside_file_provider <path>: true when <path> is in a folder synced by a File Provider (iCloud
# Drive's Desktop & Documents, for one), whose root carries the domain's identifier.
inside_file_provider() {
    local dir
    dir="$(cd "$(dirname "$1")" && pwd -P)" || return 1
    while true; do
        if xattr -p com.apple.file-provider-domain-id "$dir" >/dev/null 2>&1; then
            return 0
        fi
        [[ "$dir" != / ]] || return 1
        dir="$(dirname "$dir")"
    done
}

# pixel_size <image>: its size in pixels as WxH; fails if it isn't a readable image.
pixel_size() {
    sips -g pixelWidth -g pixelHeight "$1" 2>/dev/null | awk '
        /pixelWidth:/ { w = $2 }
        /pixelHeight:/ { h = $2 }
        END { if (w ~ /^[0-9]+$/ && h ~ /^[0-9]+$/) print w "x" h; else exit 1 }'
}

# thumbnail_problem <png> <WxH>: what is wrong with a thumbnail of the screen saver, if anything.
thumbnail_problem() {
    local name size
    name="$(basename "$1")"
    if [[ ! -f "$1" ]]; then
        printf ' manca %s;' "$name"
    elif ! size="$(pixel_size "$1")"; then
        printf " %s non è un'immagine leggibile;" "$name"
    elif [[ "$size" != "$2" ]]; then
        printf ' %s è %s invece di %s;' "$name" "$size" "$2"
    fi
}

# bundle_difference <bundle> <other bundle>: the first path, relative to the bundles, that differs
# or exists in only one of them; fails when the bundles are the same. diff ignores extended
# attributes, such as the Finder info that iCloud Drive adds.
bundle_difference() {
    local line
    line="$(diff -rq "$1" "$2" 2>&1)" && return 1
    line="$(head -n 1 <<<"$line")"
    line="${line#Files }"
    line="${line%% and *}"
    line="${line#Only in }"
    line="${line/: //}"
    line="${line#"$1"}"
    line="${line#"$2"}"
    printf '%s\n' "${line#/}"
}

# MARK: - Checks

check_architectures() {
    local binary archs arch missing=""
    for binary in "$app/Contents/MacOS/TicMac" "$app/Contents/Resources/TicMac.saver/Contents/MacOS/TicMacSaver"; do
        archs="$(lipo -archs "$binary" 2>&1)" || {
            fail "a) Architetture: $binary non leggibile ($archs)"
            return
        }
        for arch in arm64 x86_64; do
            [[ " $archs " == *" $arch "* ]] || missing+=" $(basename "$binary")/$arch"
        done
    done
    if [[ -n "$missing" ]]; then
        fail "a) Architetture: mancano$missing"
    else
        pass "a) Architetture: TicMac e TicMacSaver contengono arm64 e x86_64"
    fi
}

check_signature() {
    local strictness=--strict note="" output
    # Such a provider tags every bundle with Finder info, again as soon as it is removed: codesign's
    # "sideband" check rejects it although the signature is intact. The DMG check below verifies
    # the copy users get with every check.
    if inside_file_provider "$app"; then
        strictness=--strict=symlinks
        note=" (cartella sincronizzata da un File Provider: controllo sideband escluso)"
    fi
    if output="$(codesign --verify --deep "$strictness" "$app" 2>&1)"; then
        pass "b) Firma: codesign --verify --deep $strictness$note"
    else
        fail "b) Firma: $output"
    fi
}

check_saver() {
    local saver="$app/Contents/Resources/TicMac.saver" arch output status problems tested=""
    local archs=("$(uname -m)")
    if rosetta_available; then
        archs+=(x86_64)
    fi
    # The pictures of the saver in System Settings' list of screen savers.
    problems="$(thumbnail_problem "$saver/Contents/Resources/thumbnail.png" 90x58)"
    problems+="$(thumbnail_problem "$saver/Contents/Resources/thumbnail@2x.png" 180x116)"
    for arch in "${archs[@]}"; do
        output="$(build_helper saver-host "$arch" 2>&1)" || {
            problems+=" host di prova non compilato ($arch): $output;"
            break
        }
        output="$(run_with_timeout 60 "$WORK/saver-host-$arch" "$saver" 3 2>&1)" || {
            status=$?
            problems+=" $arch: ${output:-terminato con $(exit_description "$status")};"
            break
        }
        tested+="${tested:+, }$arch"
    done
    if [[ -n "$problems" ]]; then
        fail "c) Salvaschermo:${problems%;}"
    else
        pass "c) Salvaschermo: TicMacSaverView si carica, si avvia, disegna (immagine non nera) e si ferma," \
            "a schermo intero e in anteprima ($tested); miniature 90x58 e 180x116"
    fi
}

check_snapshots() {
    local out="$WORK/snapshots" output status png name size pixels count=0 wrong="" intel=""
    output="$("$ROOT/scripts/dev-snapshots.sh" --app "$app" --out "$out" 2>&1)" || {
        fail "d) Snapshot: $(printf '%s\n' "$output" | tail -n 1)"
        return
    }
    for png in "$out"/*.png; do
        [[ -f "$png" ]] || continue
        name="$(basename "$png" .png)"
        size="$(sed -E 's/^[^-]+-([0-9]+x[0-9]+).*/\1/' <<<"$name")"
        pixels="$(pixel_size "$png")" || pixels="illeggibile"
        [[ "$pixels" == "$size" ]] || wrong+=" $name ($pixels)"
        count=$((count + 1))
    done
    if ((count == 0)); then
        fail "d) Snapshot: nessuna immagine prodotta"
        return
    elif [[ -n "$wrong" ]]; then
        fail "d) Snapshot: dimensioni sbagliate:$wrong"
        return
    fi
    if rosetta_available; then
        output="$(run_with_timeout 120 arch -x86_64 "$app/Contents/MacOS/TicMac" \
            --snapshot "$WORK/snapshots-x86_64" --size 480x300 --thumbnail 2>&1)" || {
            status=$?
            fail "d) Snapshot: l'app x86_64 (Rosetta) non disegna i quadranti:" \
                "${output:-terminata con $(exit_description "$status")}"
            return
        }
        intel="; anche l'app x86_64 (Rosetta) disegna tutti i quadranti"
    fi
    pass "d) Snapshot: $count immagini del set di dev-snapshots.sh, tutte delle dimensioni richieste$intel"
}

check_wallpaper() {
    local arch report="$WORK/wallpaper.jsonl" log="$WORK/wallpaper.log" output status
    arch="$(uname -m)"
    output="$(build_helper wallpaper-check "$arch" 2>&1)" || {
        fail "e) Sfondo: verifica non compilata: $output"
        return
    }
    run_with_timeout 30 "$app/Contents/MacOS/TicMac" --selftest-wallpaper 3 >"$report" 2>"$log"
    status=$?
    if ((status == 124)); then
        fail "e) Sfondo: il self-test non è terminato entro 30 s"
        return
    elif ((status != 0)); then
        output="$(tail -n 3 "$log")"
        fail "e) Sfondo: il self-test è terminato con $(exit_description "$status")${output:+: $output}"
        return
    fi
    if output="$("$WORK/wallpaper-check-$arch" "$report" 2>&1)"; then
        pass "e) Sfondo: una finestra per schermo, $output"
    else
        fail "e) Sfondo: $output"
    fi
}

check_dmg() {
    local volume="$WORK/volume" bundle output target problems=""
    local rebuild="ricrea il DMG con scripts/build.sh oppure usa --no-dmg"
    if [[ -z "$dmg" ]]; then
        echo "SKIP  f) DMG (--no-dmg)"
        return
    fi
    [[ -f "$dmg" ]] || {
        fail "f) DMG: $dmg non trovato ($rebuild)"
        return
    }
    output="$(hdiutil verify "$dmg" 2>&1)" || {
        fail "f) DMG: hdiutil verify: $(printf '%s\n' "$output" | tail -n 1)"
        return
    }
    mkdir -p "$volume"
    output="$(hdiutil attach -nobrowse -readonly -noverify -noautoopen -mountpoint "$volume" "$dmg" 2>&1)" || {
        fail "f) DMG: hdiutil attach: $output"
        return
    }
    MOUNTED="$volume"
    bundle="$volume/TicMac.app"
    if [[ ! -d "$bundle" ]]; then
        problems+=" manca TicMac.app;"
    else
        if ! output="$(codesign --verify --deep --strict "$bundle" 2>&1)"; then
            problems+=" firma: $output;"
        fi
        # The checks above tested $app: the DMG must hold that very build, not an older one
        # (SKIP_DMG=1 builds leave dist/ as it was).
        if ! cmp -s "$app/Contents/MacOS/TicMac" "$bundle/Contents/MacOS/TicMac"; then
            problems+=" contiene un'altra build di TicMac.app (eseguibile diverso da $app): $rebuild;"
        elif output="$(bundle_difference "$app" "$bundle")"; then
            problems+=" TicMac.app è diversa da $app ($output): $rebuild;"
        fi
    fi
    if [[ -L "$volume/Applications" ]]; then
        target="$(readlink "$volume/Applications")"
        [[ "$target" == /Applications ]] || problems+=" il collegamento Applications punta a $target;"
    elif [[ -e "$volume/Applications" ]]; then
        problems+=" Applications non è un collegamento a /Applications;"
    else
        problems+=" manca il collegamento Applications;"
    fi
    if hdiutil detach -quiet "$volume"; then
        MOUNTED=""
    else
        problems+=" hdiutil detach non riuscito;"
    fi
    if [[ -n "$problems" ]]; then
        fail "f) DMG:${problems%;}"
    else
        pass "f) DMG: verificato; contiene TicMac.app identica a quella controllata (firma verificata con" \
            "--strict) e Applications -> /Applications"
    fi
}

# What TicMac may write in the user's Library: the checks must leave all of it as it was.
user_paths=(
    "$HOME/Library/Application Support/TicMac"
    "$HOME/Library/Screen Savers/TicMac.saver"
    "$HOME/Library/Preferences/com.andreagrim96.TicMac.plist"
    "$HOME/Library/Preferences/TicMac.plist"
    "$HOME/Library/Saved Application State/com.andreagrim96.TicMac.savedState"
)
fingerprint() { stat -f '%m %z' "$1" 2>/dev/null || echo assente; }

check_user_files() {
    local i changed=""
    for i in "${!user_paths[@]}"; do
        if [[ "$(fingerprint "${user_paths[$i]}")" != "${fingerprints[$i]}" ]]; then
            changed+=" ${user_paths[$i]}"
        fi
    done
    if [[ -n "$changed" ]]; then
        fail "g) Sistema: file creati o modificati:$changed"
    else
        pass "g) Sistema: impostazioni, salvaschermo installato e preferenze intatti"
    fi
}

# MARK: - Run

step "Smoke test di $app"
fingerprints=()
for path in "${user_paths[@]}"; do
    fingerprints+=("$(fingerprint "$path")")
done

check_architectures
check_signature
check_saver
check_snapshots
check_wallpaper
check_dmg
check_user_files

if ((failures > 0)); then
    step "$failures controlli non superati"
    exit 1
fi
step "Tutti i controlli superati"
