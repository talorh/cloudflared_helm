# AGENTS.md: using this chart in another project

Instructions for coding agents that add this chart to a broader project: an
umbrella chart, a platform repository, or an Argo CD or Flux setup. This file
lives inside the chart so it travels with any copy.

If you are changing the chart in its own repository
(<https://github.com/talorh/cloudflared_helm>), follow the root `AGENTS.md`
there instead. Humans should read the repository's `README.md`.

## Secrets come first

A tunnel token or credentials JSON lets anyone who holds it run a connector for
that tunnel and receive its traffic. Treat a leak as a compromise: rotate the
token in Cloudflare, don't just delete the commit.

Rules, in order of importance:

1. **Never write a token or credentials JSON into the host project.** Not in
   `values.yaml`, an example, a test, a script, a README, a commit message, a
   PR description, a Kubernetes manifest or a `.env` file. Tokens are base64
   JSON starting `eyJhIjo`; credentials JSON contains `TunnelSecret`. If you see either in a
   file you are about to write or commit, stop.
2. **Never ask the user to paste a token into the chat**, and never echo,
   `cat`, `kubectl get secret -o yaml`, `helm get values` or `base64 -d` one
   into your output. Tell the user to create the secret themselves (commands
   below) and refer to it by name.
3. **Use a secret source that keeps the secret out of Git and out of Helm.**
   Prefer, in this order:
   - `secretProviderClass`: Azure Key Vault, AWS Secrets Manager, Google Secret
     Manager or Vault through the Secrets Store CSI Driver. The secret never
     becomes a Kubernetes Secret or a Helm value.
   - `existingSecret`: a Secret created outside the chart, by External Secrets
     Operator, Sealed Secrets or the user by hand.
   - `tunnelTokens` / `tunnelCredentials`: only from an encrypted values file
     (SOPS, helm-secrets) or `--set-file` in a pipeline that already injects
     secrets. The secret is then stored in the Helm release record and shown
     by `helm get values`. Never put these keys in a plaintext values file.
4. **Placeholders only.** In values files, docs and examples, reference
   secrets by name (`existingSecret.name: web-tunnel`) and never write a
   real-looking token, even a fake one, outside a clearly marked test fixture.
5. **Guard the host repository before the first commit**:
   - Add to its `.gitignore`: `*.token`, `*credentials*.json`, `*.dec.yaml`,
     `*.local.yaml`, `values.local.yaml`, `secrets.yaml`, `kubeconfig*`, `.env`.
   - Add this pre-commit hook, or the equivalent CI step, adjusting `exclude`
     to wherever the vendored chart's tests live:

     ```yaml
     - repo: local
       hooks:
         - id: no-plaintext-tunnel-secrets
           name: Check tunnel secrets are not committed
           entry: >-
             sh -c 'if grep -nE "eyJhIjo[i]|TunnelSecre[t]: *[A-Za-z0-9+/=]{20,}" "$@"; then
             echo "Plaintext tunnel secret."; exit 1; fi' --
           language: system
           files: \.ya?ml$
           exclude: /cloudflared/tests/
     ```

   - Before every commit, run
     `git diff --cached | grep -nE 'eyJhIjo[i]|TunnelSecre[t]'` and expect no
     output.
6. **Keep the chart's secret handling intact.** The secret is mounted as a
   `0440` file and passed as `token-file` or `credentials-file`. Do not move it
   into an environment variable (`TUNNEL_TOKEN`) or `args`: cloudflared logs
   its environment at start-up. Keep one tunnel per Deployment and Secret so a
   pod can read only its own secret.
7. **Keep the metrics port inside the cluster.** `/config` and `/diag/*` on it
   reveal origin addresses and tunnel IDs. Do not expose the metrics Service
   through a LoadBalancer, Ingress or Route.

Commands to give the user, rather than running them with a real token
yourself:

```sh
kubectl create namespace cloudflared
kubectl -n cloudflared create secret generic web-tunnel --from-file=token=./web.token
rm ./web.token
```

## Choose how to bring the chart in

The chart is not published to a Helm repository or OCI registry. Pick one:

| Approach | When | How |
| --- | --- | --- |
| Point at this repository | Argo CD or Flux, no umbrella chart | Argo CD: `repoURL` this repository, `path: charts/cloudflared`, `targetRevision` a commit SHA. Flux: a `GitRepository` with `ref.commit`, and a `HelmRelease` with `chart.spec.chart: ./charts/cloudflared` |
| Vendor a copy | The host project owns its manifests, or needs to patch the chart | Copy `charts/cloudflared/` to, for example, `vendor/cloudflared/`. Record the upstream commit SHA (see [Record the integration](#record-the-integration)) |
| Git submodule | The host project already uses submodules | `git submodule add https://github.com/talorh/cloudflared_helm vendor/cloudflared_helm` and point at `vendor/cloudflared_helm/charts/cloudflared` |

Pin to a commit SHA, never a moving branch. Helm cannot install from a Git URL
directly.

### As a dependency of an umbrella chart

Keep the vendored chart **outside** the umbrella's `charts/` directory, or
`helm dependency build` adds a packaged copy next to the unpacked one:

```yaml
# deploy/platform/Chart.yaml
dependencies:
  - name: cloudflared
    version: 0.1.0                              # match vendor/cloudflared/Chart.yaml
    repository: file://../../vendor/cloudflared  # relative to this Chart.yaml
    condition: cloudflaredEnabled               # a parent key, see below
```

```yaml
# deploy/platform/values.yaml
cloudflaredEnabled: true
cloudflared:
  platform: kubernetes
  tunnels:
    - name: web
      existingSecret:
        name: web-tunnel
```

Then `helm dependency build deploy/platform`. Add `deploy/platform/charts/`
and `Chart.lock` to the host's `.gitignore` unless the project commits them.

Things that differ from installing the chart on its own:

- **No `enabled` key.** `values.schema.json` sets `additionalProperties: false`,
  so `condition: cloudflared.enabled` fails with
  `additional properties 'enabled' not allowed`. Put the condition on a parent
  key such as `cloudflaredEnabled`, or use `tags`. `global` is allowed.
- **Values nest under the dependency name**, `cloudflared:`, or under its
  `alias`. An alias also replaces `cloudflared` in object names:
  `alias: tunnel` gives `<release>-tunnel-<name>`.
- **Namespace.** Every object goes into the umbrella release's namespace. The
  pods meet Pod Security `restricted`, so that namespace can enforce it, but
  other workloads sharing it must too. A dedicated namespace is simpler.
- **Object names** are `<release>-cloudflared-<tunnel>` and must stay within
  63 characters. Tunnel names are capped at 50; a long umbrella release name
  can still push past the limit, and the chart fails with a message saying so.
  Use `fullnameOverride` to shorten them.
- **Service account name.** Cloud identity bindings (AKS federated credential,
  EKS Pod Identity, GKE IAM principal) name the service account. Set
  `serviceAccount.name` explicitly so it doesn't change with the release name.

## Settings to decide explicitly

- `platform`: set `kubernetes` or `openshift`. `auto` only works with a live
  `helm install`/`upgrade`; `helm template`, Argo CD and Flux render offline
  and would get Kubernetes settings on OpenShift.
- `image.digest`: pin it in production. Keep `appVersion` or `image.tag` less
  than a year old; Cloudflare supports releases for a year.
- `networkPolicy`: if the host project enforces default-deny, turn it on and
  add each origin to `networkPolicy.extraEgress`, and the monitoring namespace
  to `networkPolicy.metricsFrom`. Without the egress rule a locally managed
  tunnel returns 502.
- `metrics.podMonitor.labels`: kube-prometheus-stack only selects PodMonitors
  labelled with its `release`.
- `secretsStoreCsi.driver`: `secrets-store-gke.csi.k8s.io` for GKE's add-on,
  the default everywhere else.

The repository's `examples/` directory has a values file per platform
(`kubernetes`, `aks`, `eks`, `gke`, `openshift`). Start from the matching one.

## Don't

- Don't run `helm install`, `upgrade`, `uninstall`, `rollout restart` or create
  a Secret against a live cluster without asking the user. Each can drop a
  running tunnel.
- Don't edit the vendored chart to change behaviour a value already controls.
  If you must patch it, keep the patch small, list it in the host project, and
  don't weaken the security context, the secret mount or `--no-autoupdate`.
- Don't add a Role, mount a service account token, or expose the pods through
  a Service of type LoadBalancer, Ingress or Route. Tunnels are outbound only.
- Don't delete the tunnel in Cloudflare when removing it from the chart unless
  the user asks; the two are separate.

## Verify offline

Run these from the host project. None touch a cluster.

```bash
helm dependency build deploy/platform        # umbrella charts only
helm lint --strict deploy/platform -f <values file>
helm template <release> deploy/platform -n <namespace> -f <values file> > /tmp/render.yaml
grep -nE 'eyJhIjo[i]|TunnelSecre[t]' /tmp/render.yaml   # expect nothing unless you used tunnelTokens on purpose
git diff --cached | grep -nE 'eyJhIjo[i]|TunnelSecre[t]' # expect nothing
```

Add `kubeconform -strict` on the render if the host project has it. Tell the
user what you ran and that nothing was tested on a real cluster, unless it was.

## Record the integration

Add a short note to the host project's own `AGENTS.md` (or `CLAUDE.md`) so the
next agent knows:

- where the chart lives and the upstream commit SHA it came from,
- which secret source each tunnel uses, by name, never the value,
- any local patches to the vendored chart,
- that this file (`<path>/cloudflared/AGENTS.md`) holds the rules above.
