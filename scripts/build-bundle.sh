#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
staging="$root/target/central-bundle"
coordinate_path=io/github/fireharp/java-feed-freshness-canary/0.1.3
base=java-feed-freshness-canary-0.1.3.pom
destination="$staging/$coordinate_path"
bundle="$root/target/central-publishing/central-bundle.zip"
artifact="$root/target/$base"

[[ -s "$artifact" ]] || { echo "Maven POM artifact is missing" >&2; exit 1; }
[[ -s "$artifact.asc" ]] || { echo "Maven GPG signature is missing" >&2; exit 1; }

mkdir -p "$destination" "$(dirname "$bundle")"
cp "$artifact" "$destination/$base"
cp "$artifact.asc" "$destination/$base.asc"

md5 -q "$destination/$base" > "$destination/$base.md5"
shasum -a 1 "$destination/$base" | awk '{print $1}' > "$destination/$base.sha1"
shasum -a 256 "$destination/$base" | awk '{print $1}' > "$destination/$base.sha256"
shasum -a 512 "$destination/$base" | awk '{print $1}' > "$destination/$base.sha512"

(
  cd "$staging"
  zip -q -X "$bundle" \
    "$coordinate_path/$base" \
    "$coordinate_path/$base.asc" \
    "$coordinate_path/$base.md5" \
    "$coordinate_path/$base.sha1" \
    "$coordinate_path/$base.sha256" \
    "$coordinate_path/$base.sha512"
)
