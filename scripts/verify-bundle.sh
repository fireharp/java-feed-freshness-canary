#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
bundle="$root/target/central-publishing/central-bundle.zip"
coordinate_path=io/github/fireharp/java-feed-freshness-canary/0.1.0
base=java-feed-freshness-canary-0.1.0.pom

if [[ ! -f $bundle ]]; then
  echo "bundle missing: $bundle" >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unzip -q "$bundle" -d "$work"
dir="$work/$coordinate_path"

entries=$(unzip -Z1 "$bundle" | LC_ALL=C sort)
expected=$(printf '%s\n' \
  "$coordinate_path/$base" \
  "$coordinate_path/$base.asc" \
  "$coordinate_path/$base.md5" \
  "$coordinate_path/$base.sha1" \
  "$coordinate_path/$base.sha256" \
  "$coordinate_path/$base.sha512" | LC_ALL=C sort)
[[ $entries == "$expected" ]] || {
  echo "bundle must contain exactly the six expected POM entries" >&2
  printf 'actual:\n%s\n' "$entries" >&2
  exit 1
}

for suffix in '' .asc .md5 .sha1 .sha256 .sha512; do
  [[ -s "$dir/$base$suffix" ]] || { echo "missing bundle entry: $base$suffix" >&2; exit 1; }
done

status=$(gpg --batch --status-fd=1 --verify "$dir/$base.asc" "$dir/$base" 2>/dev/null)
valid_fingerprint=$(awk '$2 == "VALIDSIG" {print $3}' <<< "$status")
[[ $valid_fingerprint == "$GPG_KEYNAME" ]] || {
  echo "signature fingerprint mismatch" >&2
  exit 1
}

check_digest() {
  local algorithm=$1 file=$2 expected actual
  expected=$(tr -d '[:space:]' < "$file.$algorithm")
  case "$algorithm" in
    md5) actual=$(md5 -q "$file") ;;
    sha1) actual=$(shasum -a 1 "$file" | awk '{print $1}') ;;
    sha256) actual=$(shasum -a 256 "$file" | awk '{print $1}') ;;
    sha512) actual=$(shasum -a 512 "$file" | awk '{print $1}') ;;
  esac
  [[ $actual == "$expected" ]] || { echo "$algorithm checksum mismatch" >&2; exit 1; }
}

for algorithm in md5 sha1 sha256 sha512; do
  check_digest "$algorithm" "$dir/$base"
done

printf 'verified %s\n' "$bundle"
