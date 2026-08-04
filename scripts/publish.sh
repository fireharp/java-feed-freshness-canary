#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

deployment_id=${1:-}
confirmation=${2:-}
expected_confirmation=publish-io.github.fireharp-java-feed-freshness-canary-0.1.0
expected_purl=pkg:maven/io.github.fireharp/java-feed-freshness-canary@0.1.0
expected_pom_purl="${expected_purl}?type=pom"
max_poll_seconds=${CENTRAL_MAX_POLL_SECONDS:-3600}

if [[ ! $deployment_id =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
  echo "usage: $0 DEPLOYMENT_ID CONFIRMATION" >&2
  exit 2
fi
if [[ $confirmation != "$expected_confirmation" ]]; then
  echo "confirmation must equal $expected_confirmation" >&2
  exit 2
fi

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
evidence_dir="$root/evidence/$deployment_id"
mkdir -p "$evidence_dir"

# shellcheck source=/dev/null
. "$HOME/.onecli/env.sh"

status_url="https://central.sonatype.com/api/v1/publisher/status?id=$deployment_id"
publish_url="https://central.sonatype.com/api/v1/publisher/deployment/$deployment_id"
repository_url=https://repo.maven.apache.org/maven2/io/github/fireharp/java-feed-freshness-canary/0.1.0/java-feed-freshness-canary-0.1.0.pom
metadata_url=https://repo.maven.apache.org/maven2/io/github/fireharp/java-feed-freshness-canary/maven-metadata.xml

preflight_body="$evidence_dir/status-preflight.json"
preflight_headers="$evidence_dir/status-preflight.headers"
curl --fail-with-body --silent --show-error --request POST "$status_url" \
  --output "$preflight_body" --dump-header "$preflight_headers"
jq -e --arg purl "$expected_purl" --arg pom_purl "$expected_pom_purl" \
  '.deploymentState == "VALIDATED" and (.purls | type == "array") and
   (.purls | length >= 1 and length <= 2) and
   (.purls | index($purl) != null) and
   (all(.purls[]; . == $purl or . == $pom_purl))' \
  "$preflight_body" >/dev/null || {
    echo "deployment must be VALIDATED and contain only the expected component PURLs" >&2
    exit 1
  }

curl --fail-with-body --silent --show-error --request POST "$publish_url" \
  --output "$evidence_dir/publish-response.txt" \
  --dump-header "$evidence_dir/publish-headers.txt"

started_epoch=$(date +%s)
previous_observed_at=
previous_state=
previous_http_date=
previous_http_status=
previous_http_time=
while true; do
  observed_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  body="$evidence_dir/status-$stamp.json"
  headers="$evidence_dir/status-$stamp.headers"
  timing="$evidence_dir/status-$stamp.timing"
  curl --fail-with-body --silent --show-error --request POST "$status_url" \
    --output "$body" --dump-header "$headers" \
    --write-out '%{http_code}\t%{time_total}\n' > "$timing"
  state=$(jq -r '.deploymentState // empty' "$body")
  http_date=$(awk '/^[Dd][Aa][Tt][Ee]:/ {sub(/^[^:]+:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit}' "$headers")
  read -r http_status http_time < "$timing"
  [[ -n $state ]] || { echo "Portal status response lacks deploymentState" >&2; exit 1; }
  printf '%s\t%s\n' "$observed_at" "$state"
  if [[ $state == PUBLISHED ]]; then
    repository_observed_at=
    repository_previous_at=
    repository_started_epoch=$(date +%s)
    while [[ -z $repository_observed_at ]]; do
      repository_checked_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
      if curl --fail --silent --show-error --head "$repository_url" \
        --output "$evidence_dir/repository-pom.headers" && \
         curl --fail --silent --show-error "$metadata_url" \
        --output "$evidence_dir/maven-metadata.xml"; then
        repository_observed_at=$repository_checked_at
        break
      fi
      repository_previous_at=$repository_checked_at
      if (( $(date +%s) - repository_started_epoch >= max_poll_seconds )); then
        echo "canonical Maven repository did not expose the POM within the polling bound" >&2
        exit 1
      fi
      sleep 5
    done

    jq -n \
      --arg status "$state" \
      --arg coordinate "io.github.fireharp:java-feed-freshness-canary" \
      --arg version "0.1.0" \
      --arg purl "$expected_purl" \
      --arg publishedAt "$observed_at" \
      --arg portalHttpDate "$http_date" \
      --arg portalHttpStatus "$http_status" \
      --arg portalHttpTimeSeconds "$http_time" \
      --arg previousObservedAt "$previous_observed_at" \
      --arg previousState "$previous_state" \
      --arg previousHttpDate "$previous_http_date" \
      --arg previousHttpStatus "$previous_http_status" \
      --arg previousHttpTimeSeconds "$previous_http_time" \
      --arg deploymentId "$deployment_id" \
      --arg repositoryUrl "$repository_url" \
      --arg repositoryPreviousObservedAt "$repository_previous_at" \
      --arg repositoryObservedAt "$repository_observed_at" \
      --slurpfile portal "$body" \
      '{status:$status, coordinate:$coordinate, version:$version, purl:$purl,
        publishedAt:$publishedAt, portalHttpDate:$portalHttpDate,
        portalHttpStatus:($portalHttpStatus|tonumber),
        portalHttpTimeSeconds:($portalHttpTimeSeconds|tonumber),
        previousPoll:{observedAt:$previousObservedAt, state:$previousState,
          httpDate:$previousHttpDate,
          httpStatus:(if $previousHttpStatus == "" then null else ($previousHttpStatus|tonumber) end),
          httpTimeSeconds:(if $previousHttpTimeSeconds == "" then null else ($previousHttpTimeSeconds|tonumber) end)},
        publicationObservationInterval:{after:$previousObservedAt, through:$publishedAt,
          uncertaintySeconds:(if $previousObservedAt == "" then null else (($publishedAt|fromdateiso8601)-($previousObservedAt|fromdateiso8601)) end)},
        deploymentId:$deploymentId, repositoryUrl:$repositoryUrl,
        repositoryPreviousObservedAt:$repositoryPreviousObservedAt,
        repositoryObservedAt:$repositoryObservedAt, pollIntervalSeconds:5,
        portalStatus:$portal[0]}' > "$evidence_dir/receipt.json"
    shasum -a 256 "$evidence_dir/receipt.json" > "$evidence_dir/receipt.json.sha256"
    printf '%s\n' "$evidence_dir/receipt.json"
    exit 0
  fi
  if [[ $state == FAILED ]]; then
    echo "Central publishing failed" >&2
    exit 1
  fi
  if (( $(date +%s) - started_epoch >= max_poll_seconds )); then
    echo "Central status polling exceeded ${max_poll_seconds}s" >&2
    exit 1
  fi
  previous_observed_at=$observed_at
  previous_state=$state
  previous_http_date=$http_date
  previous_http_status=$http_status
  previous_http_time=$http_time
  sleep 5
done
