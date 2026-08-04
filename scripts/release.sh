#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

action=${1:-}
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"

case "$action" in
  bundle|upload) ;;
  *) echo "usage: $0 bundle|upload" >&2; exit 2 ;;
esac

if [[ -z ${GPG_KEYNAME:-} ]]; then
  echo "GPG_KEYNAME must contain the dedicated signing-key fingerprint" >&2
  exit 2
fi

if [[ ! $GPG_KEYNAME =~ ^[[:xdigit:]]{40}$ ]]; then
  echo "GPG_KEYNAME must be the full 40-character signing-key fingerprint" >&2
  exit 2
fi

if ! gpg --batch --list-secret-keys "$GPG_KEYNAME" >/dev/null 2>&1; then
  echo "GPG_KEYNAME does not select a local secret key" >&2
  exit 2
fi

mkdir -p target
if [[ $action == bundle ]]; then
  bundle_log=$(mktemp "${TMPDIR:-/tmp}/java-feed-canary-bundle.XXXXXX")
  trap 'rm -f "$bundle_log"' EXIT
  ./mvnw -s .mvn/settings.xml --batch-mode clean verify \
    -DskipPublishing=true 2>&1 | tee "$bundle_log"
  mv "$bundle_log" target/bundle.log
  trap - EXIT
  ./scripts/build-bundle.sh
  ./scripts/verify-bundle.sh
  exit 0
fi

if [[ ! -f .env.op ]]; then
  echo ".env.op is required; copy .env.op.example and set its op:// vault references" >&2
  exit 2
fi

upload_log=$(mktemp "${TMPDIR:-/tmp}/java-feed-canary-upload.XXXXXX")
trap 'rm -f "$upload_log"' EXIT
op run --env-file=.env.op -- ./mvnw -s .mvn/settings.xml --batch-mode clean deploy \
  2>&1 | tee "$upload_log"
mkdir -p target
mv "$upload_log" target/upload.log
trap - EXIT

deployment_id=$(sed -nE 's/.*deploymentId: ([0-9a-f-]{36}).*/\1/p' target/upload.log | tail -n 1)
if [[ -z $deployment_id ]]; then
  echo "Central validated the command without exposing a deployment ID in its log" >&2
  exit 1
fi
printf '%s\n' "$deployment_id"
