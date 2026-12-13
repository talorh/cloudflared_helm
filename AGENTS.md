# AGENTS.md

Instructions for coding agents working in this repository. Humans should start
with [README.md](README.md).

**Adding this chart to another project** (an umbrella chart, a platform repo,
Argo CD or Flux)? Read [charts/cloudflared/AGENTS.md](charts/cloudflared/AGENTS.md)
first. It covers protecting tunnel secrets, how to bring the chart in, and the
subchart gotchas. It lives inside the chart so it travels with any copy.

## Ground rules

- Ask before any commit, push, merge, tag or destructive git operation.
- Never run anything against a live cluster without asking: no `helm install`,
  `upgrade`, `uninstall`, `rollout restart` or secret change. Each can drop a
  running tunnel. Verify offline (see [Verification](#verification)).
- Keep changes scoped to the task. Leave unrelated user changes alone.
- Read `_helpers.tpl` before changing how tunnels are resolved, validated or
  how secrets reach the pod.
- Report what you changed and which checks you ran, with their results.
- `README.md`, this file and `charts/cloudflared/AGENTS.md` are the only prose
  documents. Do not add design notes, plans, ADRs, changelogs or summaries.
- Never print, paste or commit a real tunnel token or credentials JSON, and
  never ask the user for one. See [Secrets](#secrets).
- Keep the tunnel model and README conventions in step with the sibling
  [cloudflared Ansible role](https://github.com/talorh/cloudflared_ansible).

## Repository map

| Path | Purpose |
| --- | --- |
| `charts/cloudflared/` | The chart. One deployable unit. |
| `charts/cloudflared/AGENTS.md` | Instructions for agents reusing the chart in another project. Excluded from the package by `.helmignore`. Update it when a value, the secret flow or subchart behaviour changes. |
| `charts/cloudflared/values.yaml` | Operator-tunable defaults, every key commented. No logic. |
| `charts/cloudflared/values.schema.json` | Typed inputs. Source of truth for every value. `additionalProperties: false` throughout. |
| `charts/cloudflared/templates/_helpers.tpl` | Names, labels, platform detection, security contexts, and `cloudflared.tunnels`, which merges defaults and validates every tunnel. |
| `charts/cloudflared/templates/` | One file per kind. Per-tunnel objects range over `cloudflared.tunnels`. |
| `charts/cloudflared/tests/` | helm-unittest suites and `values-fixture.yaml`, with fake secrets only. |
| `examples/` | One values file per platform: `kubernetes`, `aks`, `eks`, `gke`, `openshift`. CI lints and renders each. |
| `.github/workflows/ci.yml` | Secret scan, yamllint, helm lint, unit tests, kubeconform. |
| `.pre-commit-config.yaml` | The same checks before each commit. |

## Engineering standards

### Templates

- Every per-tunnel object takes its name from the resolved tunnel's
  `resourceName` and its labels from `cloudflared.tunnelLabels`. Release-wide
  objects use `cloudflared.fullname` and `cloudflared.labels`.
- Resolve and validate tunnels only in `cloudflared.tunnels`. Templates read
  the resolved list; they do not re-read `.Values.tunnels` or merge defaults.
- `fail` messages name the tunnel and say how to fix it:
  `tunnel <name>: <what is wrong>. <what to do>.`
- Keep platform differences in helpers (`cloudflared.isOpenShift`,
  `cloudflared.sccAssignsIds`, the security context helpers), not scattered
  through templates.
- Comment only on *why* something unusual is done.

### Inputs

- Every new value goes in `values.yaml` (with a comment) **and**
  `values.schema.json` (type, enum or pattern, description) **and** the README
  Values table.
- Use the schema for type and choice validation. Use `fail` in
  `cloudflared.tunnels` only for rules the schema cannot express, such as
  cross-field checks or token format.
- A new tunnel key goes in `definitions.tunnelSettings`, in the `properties`
  lists of both `tunnelDefaults` and `tunnels.items`, or the schema rejects it.

### Secrets

- No plaintext secret in git: tokens, credentials JSON, kubeconfigs, keys. The
  `no-plaintext-tunnel-secrets` hook and CI reject tokens and `TunnelSecret`
  values in YAML outside `charts/cloudflared/tests/`.
- Test fixtures use fake tokens and credentials for a tunnel that doesn't exist.
- Never put a secret in an environment variable or in args. cloudflared logs
  its environment at start-up. The secret is a file mounted with mode `0440`,
  passed as `token-file` or `credentials-file`.
- `cloudflared.tunnels` reads secrets only to validate them and returns where
  each one lives, never the secret. Only `cloudflared.secretData` renders them.

### Writing

- Documentation uses Australian English (organise, behaviour, licence as a noun).
- Write plainly. Avoid: delve, leverage, seamless, robust, cutting-edge,
  paradigm, holistic, journey, pivotal, "testament to", "It's important to
  note", "In conclusion", "In summary". Replace adjectives with a measurable fact.

### Security baseline

These must not regress:

- Pods meet Pod Security `restricted` and OpenShift `restricted-v2`: non-root,
  read-only root filesystem, all capabilities dropped, no privilege escalation,
  `RuntimeDefault` seccomp.
- Under a `restricted` SCC, `runAsUser`, `runAsGroup` and `fsGroup` are left out.
- No service account token is mounted and no Role is created, except the SCC
  `use` Role when `openshift.scc` is not `restricted`.
- `--no-autoupdate` is always set.
- Each tunnel has its own Deployment and Secret.

## Common changes

### Release a new cloudflared version

1. Pick the release from <https://github.com/cloudflare/cloudflared/releases>
   and check the image exists for linux/amd64 and linux/arm64.
2. Set `appVersion` in `Chart.yaml` and bump the chart `version`.
3. Run the verification below.

### Add a value or tunnel key

1. Add it to `values.yaml` and `values.schema.json` (see [Inputs](#inputs)).
2. Render it in the template or in `cloudflared.config`, using the cloudflared
   config key name.
3. Add a unit test in `charts/cloudflared/tests/`.
4. Document it in the README Values or Tunnel keys table.

### Add a platform

1. Add `examples/<platform>.yaml`. CI picks it up.
2. Add a README section after the existing platforms, with the setup steps, and
   a row in the Requirements platform table.
3. If the platform needs different rendering, add a helper and a unit test.
   Prefer a value (as with `secretsStoreCsi.driver` for GKE) over a new
   `platform` choice.

### Upgrade tools

- Helm, helm-unittest and kubeconform: bump the pins in `.github/workflows/ci.yml`.
- Linters: bump `rev:` in `.pre-commit-config.yaml`.
- GitHub Actions are pinned by commit SHA with the tag in a comment. Resolve
  the new SHA with `git ls-remote https://github.com/<owner>/<repo> refs/tags/<tag>`.

## Verification

Run from the repository root. All must pass before you report done. None of
these touch a cluster.

```bash
pre-commit run --all-files
yamllint .
helm lint --strict charts/cloudflared
for f in examples/*.yaml; do helm lint --strict charts/cloudflared -f "$f"; done
helm unittest charts/cloudflared
for f in examples/*.yaml; do
  helm template ci charts/cloudflared -n ci -f "$f" \
    | kubeconform -strict -summary -kubernetes-version 1.31.0 \
        -schema-location default \
        -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'
done
```

- Say whether anything was tested on a real cluster, and which. Unit tests and
  kubeconform don't prove a pod starts, a CSI mount works or an SCC admits it.
- Never commit a failing test or regenerate a snapshot just to make it pass.
