# Corvint Cloud Action & Thin Local Shim

**Zero-Binary Distribution for Corvint**: run selective test planning, `flows gaps`, `impact`, and Read-Absence Certification in GitHub Actions and local developer workflows **without downloading or exposing the proprietary Corvint executable**.

## 1. Turn Corvint On via GitHub App + OIDC Action (`Apache-2.0`)

Install the **Corvint GitHub App** on your repositories and add the thin OIDC workflow step:

```yaml
permissions:
  contents: read
  id-token: write

steps:
  - uses: actions/checkout@v4
  - uses: beamfall/corvint-releases@main
    with:
      run-selected: "true"
```

## 2. Local Authoring (`flows.json`, `appmap.json`, `affected`) via `corvint-remote`

Developers iterate locally on uncommitted `flows.json`, `appmap.json`, or source edits using [`scripts/corvint-remote.sh`](scripts/corvint-remote.sh), which sends only uncommitted dirty-file overlays (`< 20 KB`) to `POST https://api.corvint.com/v1/workspace/overlay` and receives the narrowed test plan or `flows gaps` report.

## 3. Commercial Licensing

- **Free Tier**: Public open-source repositories (unlimited) and solo developers (1 active committer on personal private repos), plus a 30-day commercial evaluation.
- **Paid Commercial Subscription / Enterprise License Required**: Multi-developer private/commercial org repositories (`>= 2` active committers), commercial CI/CD test-skipping pipelines, and signed Ed25519 Read-Absence Certificates.
- **Open-Source Clients (`Apache-2.0`)**: `action.yml`, `scripts/corvint-plan.sh`, and `scripts/corvint-remote.sh` in this repository are licensed under [LICENSE](LICENSE).
