# Java Feed Freshness Canary

This repository publishes a synthetic POM-only component used to measure how
quickly a Maven Central release becomes visible through public metadata feeds,
search indexes, and mirrors.

## Coordinate

```text
io.github.fireharp:java-feed-freshness-canary:0.1.3
```

Every released version is permanent. Version `0.1.0` is the development-feed
baseline, `0.1.1` is the first development canary, and `0.1.3` is the
deps.dev-primary qualification canary. Version `0.1.2` remains reserved for the
production promotion canary.

## Signing key

The dedicated RSA-3072 signing key expires on 2028-08-03. Its full fingerprint
is `3C41 170F 683B F5D3 7EE2 9194 6CC1 76B5 1499 118E` and its public key is
published through `keyserver.ubuntu.com`.

## Release workflow

Prerequisites are a verified `io.github.fireharp` Central namespace, a Portal
user token referenced by `.env.op`, and the dedicated signing key selected by
`GPG_KEYNAME`.

```text
make validate
make bundle
make upload
make publish DEPLOYMENT_ID=<validated-deployment-id> \
  CONFIRM_PUBLISH=publish-io.github.fireharp-java-feed-freshness-canary-0.1.3
```

`make bundle` performs a local-only build and verifies the exact Central ZIP
layout, checksums, and signing fingerprint. `make upload` stops at Central's
`VALIDATED` state. `make publish` checks the state and exact PURL before the
permanent release, then records bounded sixty-second observations under
`evidence/`. Any HTTP 429 ends the run immediately and records the required
cooldown so an operator can wait before starting another bounded run.
