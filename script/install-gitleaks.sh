#!/usr/bin/env bash
GITLEAKS_VERSION=8.30.1
set -euo pipefail
case "$(uname -m)" in
  arm64)   asset=darwin_arm64; sha=b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5 ;;
  x86_64)  asset=darwin_x64;   sha=dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709 ;;
  *) echo "unsupported runner: $(uname -s)-$(uname -m)" >&2; exit 1 ;;
esac
f="gitleaks_${GITLEAKS_VERSION}_${asset}.tar.gz"
dir="$RUNNER_TEMP/gitleaks-${GITLEAKS_VERSION}"
mkdir -p "$dir"
curl -fsSL -o "$dir/$f" "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/$f"
echo "$sha  $dir/$f" | shasum -a 256 -c -
tar -xzf "$dir/$f" -C "$dir" gitleaks
echo "$dir" >> "$GITHUB_PATH"
"$dir/gitleaks" version
