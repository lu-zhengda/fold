#!/usr/bin/env bash
# Sourced by the release builder and its credential-free CI check.
embed_sparkle() {
    local app=$1 artifact=$2
    local framework="$app/Contents/Frameworks/Sparkle.framework"
    mkdir -p "$app/Contents/Frameworks" "$app/Contents/Resources"
    ditto "$artifact/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$framework"
    cp "$artifact/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
    # Fold runs outside App Sandbox and uses Sparkle's in-process installer launcher.
    rm -rf "$framework/XPCServices" "$framework/Versions/Current/XPCServices"
    local signing=(--force --sign "${SIGNING_IDENTITY:--}")
    if [[ "${SIGNING_IDENTITY:--}" != - ]]; then signing+=(--options runtime --timestamp); fi
    codesign "${signing[@]}" "$framework/Versions/Current/Autoupdate"
    codesign "${signing[@]}" "$framework/Versions/Current/Updater.app"
    codesign "${signing[@]}" "$framework"
}

build_bundle() {
    local app=$1
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    local bins=() args=() arch
    for arch in arm64 x86_64; do
        args=(--scratch-path ".build/release-$arch" --configuration release --triple "$arch-apple-macosx26.0")
        swift build "${args[@]}" --product Fold
        bins+=("$(swift build "${args[@]}" --show-bin-path)/Fold")
    done
    lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Fold"
    strip -S "$app/Contents/MacOS/Fold"
    for arch in arm64 x86_64; do
        lipo "$app/Contents/MacOS/Fold" -verify_arch "$arch"
    done
    embed_sparkle "$app" .build/release-arm64/artifacts/sparkle/Sparkle
    cp Resources/Info.plist "$app/Contents/"
    cp Resources/Fold.icns "$app/Contents/Resources/"
}

# Sparkle offers an update when the feed's CFBundleVersion is greater than the
# installed one, so the build number is derived from the version and grows with it.
bundle_build_number() {
    local part parts
    if [[ ! "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "expected MAJOR.MINOR.PATCH, got '$1'" >&2
        return 1
    fi
    IFS=. read -r -a parts <<< "$1"
    for part in "${parts[@]}"; do
        if [[ ! "$part" =~ ^(0|[1-9][0-9]{0,2})$ ]]; then
            echo "version components must be 0-999 without leading zeros, got '$1'" >&2
            return 1
        fi
    done
    echo $(( parts[0] * 1000000 + parts[1] * 1000 + parts[2] ))
}

stamp_version() {
    local app=$1 version=$2 build
    build=$(bundle_build_number "$version") || return 1
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" \
        -c "Set :CFBundleVersion $build" "$app/Contents/Info.plist"
}

# Fails unless the image opens as a compressed UDIF (UDZO) image. $2 names the step.
check_image() {
    local image=$1 step=$2 format
    format=$(hdiutil imageinfo "$image" 2>/dev/null | awk '/^Format: / { print $2 }' || true)
    if [[ "$format" == UDZO ]]; then
        echo "disk image is UDZO $step"
        return 0
    fi
    echo "disk image is not a readable UDZO image $step (format '${format:-unknown}')" >&2
    ls -l "$image" >&2 || true
    hdiutil imageinfo "$image" >&2 || true
    return 1
}

create_image() {
    local folder=$1 image=$2
    [[ ! -e "$image" && ! -L "$image" ]] || return 1
    ln -s /Applications "$folder/Applications"
    if hdiutil create -volname Fold -srcfolder "$folder" -fs HFS+ -format UDZO "$image" &&
        check_image "$image" "after hdiutil create"; then return 0; fi
    # Fall back to a read-write image converted to UDZO.
    local scratch
    scratch=$(mktemp -d)
    rm -f "$image"
    (
        trap 'rm -rf "$scratch"' EXIT
        hdiutil create -volname Fold -srcfolder "$folder" -fs HFS+ -format UDRW "$scratch/rw.dmg"
        hdiutil convert "$scratch/rw.dmg" -format UDZO -o "$image"
    )
    check_image "$image" "after hdiutil convert"
}
