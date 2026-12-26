#!/usr/bin/env bash
# Exercise the direct and fallback DMG paths without creating or mounting a real image.
set -euo pipefail
cd "$(dirname "$0")/.."
source script/package.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work"

hdiutil() {
    local output=${!#}
    case "$1" in
        create)
            if [[ $* == *" -format UDRW "* ]]; then
                echo UDRW > "$output"
            elif [[ $scenario == failed ]]; then
                return 1
            elif [[ $scenario == direct ]]; then
                echo UDZO > "$output"
            else
                echo corrupt > "$output"
            fi
            ;;
        convert)
            [[ $scenario != direct && $(cat "$2") == UDRW ]] || return 1
            if [[ $scenario == unreadable ]]; then echo corrupt; else echo UDZO; fi > "$output"
            ;;
        imageinfo)
            [[ $(cat "$2") == UDZO ]] || return 1
            echo "Format: UDZO"
            ;;
        *) return 1 ;;
    esac
}

for scenario in direct corrupt failed unreadable; do
    mkdir "$work/$scenario"
    image="$work/$scenario.dmg"
    expected=0
    if [[ $scenario == unreadable ]]; then expected=1; fi
    # Run under the same errexit rules as the release builder, including inside create_image.
    set +e
    (set -e; create_image "$work/$scenario" "$image") > "$work/log" 2>&1
    result=$?
    set -e
    if [[ $result != "$expected" ]]; then
        echo "FAIL disk image scenario $scenario (exit $result, expected $expected)" >&2
        exit 1
    fi
    if [[ $result == 0 ]]; then [[ $(cat "$image") == UDZO ]]; fi
done
echo "PASS disk image fallback"
