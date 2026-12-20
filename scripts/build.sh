#!/bin/bash
# Builds TicMac.app (universal) with the TicMac.saver screen saver inside, signs them and packs
# the app into dist/TicMac-<version>.dmg. Needs only the Command Line Tools (no Xcode project).
# The options are environment variables: see usage below, or run scripts/build.sh --help.
#
# Everything is compiled, assembled, signed and verified in a private temporary folder; only the
# finished bundles and the DMG are copied to build/ and dist/. The repository may be in a folder
# synced by iCloud Drive (Desktop & Documents): its File Provider tags every bundle there with
# Finder info within a fraction of a second, and tags it again right after the tag is removed.
# codesign refuses to sign a tagged bundle, and a DMG made from one would ship the tag.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

usage() {
    cat <<'EOF'
uso: scripts/build.sh

Compila TicMac.app (con il salvaschermo TicMac.saver incluso), la firma e crea il DMG.
Risultati: build/TicMac.app, build/TicMac.saver e dist/TicMac-<versione>.dmg.

Variabili d'ambiente facoltative:
  VERSION=1.2.3        versione (predefinita: il file VERSION)
  BUILD_NUMBER=42      numero di build (predefinito: il numero di commit git, altrimenti 1)
  SIGN_IDENTITY=...    identità di firma di codesign (predefinita "-": firma ad-hoc)
  ARCHS="arm64"        architetture (predefinite "arm64 x86_64")
  SKIP_DMG=1           si ferma all'app firmata, senza DMG
EOF
}

case "${1:-}" in
    "") ;;
    -h | --help)
        usage
        exit 0
        ;;
    *)
        usage >&2
        die "Argomento sconosciuto: $1 (le opzioni sono variabili d'ambiente)"
        ;;
esac

STAGE=""
finish() {
    local status=$?
    if [[ -n "$STAGE" ]]; then
        # The thumbnail step runs the staged app, which registers it with LaunchServices.
        unregister_app "$STAGE/TicMac.app"
        rm -rf "$STAGE"
    fi
    if ((status != 0)); then
        warn "Build interrotta (codice $status)."
    fi
}
trap finish EXIT

MIN_MACOS=14.0
DIST_DIR="$ROOT/dist"
APP="$BUILD_DIR/TicMac.app"
SAVER="$BUILD_DIR/TicMac.saver"
ICON="$ROOT/Resources/AppIcon.icns"

# MARK: - Inputs

VERSION="$(project_version)"
if [[ -z "${BUILD_NUMBER:-}" ]]; then
    BUILD_NUMBER="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
ARCHS="${ARCHS:-arm64 x86_64}"
SKIP_DMG="${SKIP_DMG:-0}"

version_format='^[0-9]+(\.[0-9]+){0,2}$'
[[ $VERSION =~ $version_format ]] || die "VERSION non valida: '$VERSION' (formato: 1.2.3)"
[[ $BUILD_NUMBER =~ $version_format ]] || die "BUILD_NUMBER non valido: '$BUILD_NUMBER' (formato: 42)"
read -r -a arch_list <<<"$ARCHS"
((${#arch_list[@]} > 0)) || die "ARCHS è vuoto"
for arch in "${arch_list[@]}"; do
    case "$arch" in
        arm64 | x86_64) ;;
        *) die "Architettura non supportata: '$arch' (valori ammessi: arm64, x86_64)" ;;
    esac
done

for tool in xcrun swiftc lipo codesign plutil ditto; do
    command -v "$tool" >/dev/null || die "Manca '$tool': installa i Command Line Tools (xcode-select --install)"
done
SDK="$(xcrun --show-sdk-path)" || die "SDK di macOS non trovato: installa i Command Line Tools"

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    signature_label="ad-hoc"
else
    signature_label="$SIGN_IDENTITY"
fi
step "TicMac $VERSION (build $BUILD_NUMBER) | ${arch_list[*]} | firma: $signature_label"
info "$(swiftc --version 2>/dev/null | head -n 1)"
info "SDK: $SDK"

rm -rf "$APP" "$SAVER"
STAGE="$(mktemp -d -t ticmac-build)" || die "Impossibile creare una cartella temporanea"
OBJ_DIR="$STAGE/obj"
STAGED_APP="$STAGE/TicMac.app"
STAGED_SAVER="$STAGE/TicMac.saver"
mkdir -p "$OBJ_DIR"

# MARK: - Helpers

# compile <Sources subfolder> <swiftc arguments...>: compiles every .swift file of the folder
# with the current architecture's $swift_flags.
compile() {
    local folder=$1 files=() file
    shift
    while IFS= read -r file; do
        files+=("$file")
    done < <(find "$ROOT/Sources/$folder" -type f -name '*.swift' | LC_ALL=C sort)
    [[ ${#files[@]} -gt 0 ]] || die "Nessun file Swift in Sources/$folder"
    swiftc "${swift_flags[@]}" "$@" "${files[@]}"
}

# universal <name>: joins the per-architecture builds of obj/<arch>/<name> into obj/<name>.
universal() {
    local inputs=() arch
    for arch in "${arch_list[@]}"; do
        inputs+=("$OBJ_DIR/$arch/$1")
    done
    lipo -create "${inputs[@]}" -output "$OBJ_DIR/$1"
}

# unstaged <text>: the text with the staging folder left out of its paths (TicMac.app/...): the
# folder is deleted as soon as the build ends, so messages name the bundles instead.
unstaged() {
    printf '%s\n' "${1//"$STAGE"\//}"
}

# write_info_plist <template> <destination>: fills in the version placeholders.
write_info_plist() {
    sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUMBER/g" "$1" > "$2"
    plutil -lint -s "$2" || die "Info.plist non valido: $(unstaged "$2")"
}

# sign <bundle>: hardened runtime and secure timestamp only with a real identity (notarization
# needs both; an ad-hoc signature can have neither).
sign() {
    local options=(--force --sign "$SIGN_IDENTITY") output
    if [[ "$SIGN_IDENTITY" != "-" ]]; then
        options+=(--options runtime --timestamp)
    fi
    output="$(codesign "${options[@]}" "$1" 2>&1)" || die "Firma di $(basename "$1") non riuscita: $(unstaged "$output")"
}

# MARK: - App icon (a committed input: regenerated only when missing)

if [[ ! -f "$ICON" ]]; then
    step "Icona mancante: la genero (Resources/AppIcon.icns)"
    swiftc -O -swift-version 5 -sdk "$SDK" -target "$(uname -m)-apple-macos$MIN_MACOS" \
        "$ROOT/scripts/make-icon.swift" -o "$OBJ_DIR/make-icon"
    "$OBJ_DIR/make-icon" "$OBJ_DIR/AppIcon.iconset"
    iconutil --convert icns --output "$ICON" "$OBJ_DIR/AppIcon.iconset"
fi

# MARK: - Compile

for arch in "${arch_list[@]}"; do
    obj="$OBJ_DIR/$arch"
    mkdir -p "$obj"
    swift_flags=(-O -wmo -swift-version 5 -sdk "$SDK" -target "$arch-apple-macos$MIN_MACOS" -parse-as-library)
    # -force_load links every object of the static library, so nothing reached only at run time
    # (protocol conformances, type metadata) is dropped.
    core_link=(-I "$obj" -Xlinker -force_load -Xlinker "$obj/libTicMacCore.a")

    step "[$arch] TicMacCore"
    compile Core -module-name TicMacCore \
        -emit-module -emit-module-path "$obj/TicMacCore.swiftmodule" \
        -emit-library -static -o "$obj/libTicMacCore.a"

    step "[$arch] TicMac (app)"
    compile App -module-name TicMac "${core_link[@]}" -o "$obj/TicMac"

    step "[$arch] TicMacSaver (salvaschermo)"
    compile Saver -module-name TicMacSaver "${core_link[@]}" -Xlinker -bundle -o "$obj/TicMacSaver"
done

if ((${#arch_list[@]} > 1)); then
    step "Binari universali"
else
    step "Binari solo ${arch_list[0]}"
fi
universal TicMac
universal TicMacSaver
info "TicMac: $(lipo -archs "$OBJ_DIR/TicMac") | TicMacSaver: $(lipo -archs "$OBJ_DIR/TicMacSaver")"

# MARK: - Bundles

step "Assemblo TicMac.saver"
mkdir -p "$STAGED_SAVER/Contents/MacOS" "$STAGED_SAVER/Contents/Resources"
write_info_plist "$ROOT/Resources/Saver-Info.plist" "$STAGED_SAVER/Contents/Info.plist"
cp "$OBJ_DIR/TicMacSaver" "$STAGED_SAVER/Contents/MacOS/TicMacSaver"

step "Assemblo TicMac.app"
mkdir -p "$STAGED_APP/Contents/MacOS" "$STAGED_APP/Contents/Resources"
write_info_plist "$ROOT/Resources/App-Info.plist" "$STAGED_APP/Contents/Info.plist"
printf 'APPL????' > "$STAGED_APP/Contents/PkgInfo"
cp "$OBJ_DIR/TicMac" "$STAGED_APP/Contents/MacOS/TicMac"
# -X: without extended attributes. A Finder tag or label on the repo's copy would make codesign
# refuse the bundle.
cp -X "$ICON" "$STAGED_APP/Contents/Resources/AppIcon.icns"

step "Miniature del salvaschermo"
if ! run_with_timeout 60 "$STAGED_APP/Contents/MacOS/TicMac" --saver-thumbnails "$STAGED_SAVER/Contents/Resources" \
    >/dev/null || ! compgen -G "$STAGED_SAVER/Contents/Resources/thumbnail*.png" >/dev/null; then
    warn "Miniature non generate: Impostazioni di Sistema mostrerà un'anteprima generica."
fi

# MARK: - Signature (inside-out: the screen saver, then the app that contains it)

step "Firma ($signature_label)"
sign "$STAGED_SAVER"
ditto "$STAGED_SAVER" "$STAGED_APP/Contents/Resources/TicMac.saver"
sign "$STAGED_APP"
output="$(codesign --verify --strict --deep "$STAGED_APP" 2>&1)" ||
    die "Verifica della firma non riuscita: $(unstaged "$output")"
info "Firme verificate"

ditto "$STAGED_SAVER" "$SAVER"
ditto "$STAGED_APP" "$APP"

# MARK: - DMG

dmg=""
if [[ "$SKIP_DMG" == "1" ]]; then
    step "DMG saltato (SKIP_DMG=1)"
    info "Per lo smoke test di questa build:  scripts/smoke-test.sh --no-dmg"
else
    command -v hdiutil >/dev/null || die "Manca 'hdiutil'"
    step "DMG"
    content="$STAGE/dmg"
    mkdir -p "$content" "$DIST_DIR"
    ditto "$STAGED_APP" "$content/TicMac.app"
    ln -s /Applications "$content/Applications"
    image="$STAGE/TicMac-$VERSION.dmg"
    # hdiutil's output is shown only on failure. It occasionally fails with "Resource busy":
    # retry a couple of times.
    for attempt in 1 2 3; do
        output="$(hdiutil create -volname "TicMac" -srcfolder "$content" -ov -format UDZO "$image" 2>&1)" && break
        ((attempt < 3)) || die "hdiutil create non riuscito: $(unstaged "$output")"
        warn "hdiutil create non riuscito, riprovo..."
        sleep 2
    done
    if [[ "$SIGN_IDENTITY" != "-" ]]; then
        output="$(codesign --force --sign "$SIGN_IDENTITY" --timestamp "$image" 2>&1)" ||
            die "Firma del DMG non riuscita: $(unstaged "$output")"
    fi
    output="$(hdiutil verify "$image" 2>&1)" || die "Verifica del DMG non riuscita: $(unstaged "$output")"
    dmg="$DIST_DIR/TicMac-$VERSION.dmg"
    mv -f "$image" "$dmg"
    info "Immagine verificata"
fi

# MARK: - Summary

echo
step "Fatto in $SECONDS s"
info "App:          $APP"
info "Salvaschermo: $APP/Contents/Resources/TicMac.saver"
info "Versione:     $VERSION (build $BUILD_NUMBER), $(lipo -archs "$APP/Contents/MacOS/TicMac")"
info "Firma:        $signature_label"
if [[ -n "$dmg" ]]; then
    info "DMG:          $dmg"
    info "Dimensione:   $(du -h "$dmg" | cut -f1 | tr -d ' ') ($(stat -f%z "$dmg") byte)"
    info "SHA-256:      $(shasum -a 256 "$dmg" | cut -d' ' -f1)"
fi
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    info "Firma ad-hoc: al primo avvio macOS chiederà conferma"
    info "(Impostazioni di Sistema > Privacy e sicurezza > Apri comunque)."
fi
