# fwozen/gate-action

Stop a deploy while a [Fwozen](https://fwozen.com) freeze is active:

```yaml
- uses: fwozen/gate-action@v1
  with:
    token: ${{ secrets.FWOZEN_TOKEN }}
```

Put it as the first step of any deploy job. When the branch (or the whole org) is frozen in
Fwozen, the step fails and the deploy never starts. When it's thawed, the step is a sub-second
API check.

## Inputs

| Input | Default | Notes |
| --- | --- | --- |
| `token` | *(required)* | A Fwozen API key (`fwz_…`) with `freeze:read`. Keep it in a secret. |
| `repo` | `${{ github.repository }}` | `owner/name` to check. |
| `branch` | *(unset)* | Branch to check; omitted = the repo/org-wide answer. |
| `pr-number` | *(unset)* | Reported for exception visibility. **Never changes the decision** — a per-PR merge exception does not unblock deploys (SPEC §3.6). |
| `fail-on-frozen` | `true` | Set `false` to only export outputs and decide yourself. |
| `api-url` | `https://api.fwozen.com` | Override for self-hosted/testing. |
| `fail-open` | `false` | **Dangerous.** See below. |

## Outputs

| Output | Example |
| --- | --- |
| `frozen` | `true` |
| `reason` | `Black Friday freeze` |
| `thaws-at` | `2026-12-01T09:00:00.000Z` |

## Fail-closed semantics (the point of this action)

The gate treats **any** of the following as *frozen*: a non-2xx response, a timeout (10 s per
attempt, 3 attempts with backoff), or a response missing the `Fwozen-Frozen` header. A deploy gate
that fails open is not a gate. If you genuinely prefer deploying when the freeze state is unknown,
set `fail-open: true` — the step then passes with a loud warning.

The decision comes from the `Fwozen-Frozen` response **header**, which tracks the *deploy*
decision (`allowDeployments`), not the merge decision — a freeze created with
`blocksDeploys: false` freezes merges without stopping deploys, and this action respects that.

## Examples

Gate a deploy job:

```yaml
deploy:
  runs-on: ubuntu-latest
  steps:
    - uses: fwozen/gate-action@v1
      with:
        token: ${{ secrets.FWOZEN_TOKEN }}
        branch: main
    - run: ./deploy.sh
```

Report-only (decide yourself):

```yaml
- uses: fwozen/gate-action@v1
  id: gate
  with:
    token: ${{ secrets.FWOZEN_TOKEN }}
    fail-on-frozen: false
- if: steps.gate.outputs.frozen == 'true'
  run: echo "Frozen (${{ steps.gate.outputs.reason }}) — deploying to staging only"
```

## Why a composite action

Composite + bash + curl means zero install time, zero dependencies, and identical behavior on
every runner OS with bash and python3 (used only to parse the JSON body for outputs). The core
logic lives in [`gate.sh`](./gate.sh) and is tested against a mock server in [`test/`](./test) —
including the required "a 503 aborts the gate" case — without needing GitHub Actions.

<!-- freeze-drill: temporary test PR, will be closed without merging -->
