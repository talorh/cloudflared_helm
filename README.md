# cloudflared with Helm

[![CI](https://github.com/talorh/cloudflared_helm/actions/workflows/ci.yml/badge.svg)](https://github.com/talorh/cloudflared_helm/actions/workflows/ci.yml)
![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue)

Run any number of Cloudflare Tunnels on Kubernetes: self-managed clusters, AKS, EKS, GKE and
OpenShift. Each tunnel gets its own Deployment of connector pods, `<release>-cloudflared-<name>`,
locked down to Pod Security `restricted` and OpenShift `restricted-v2`.

> **Not a Cloudflare product, and not supported by Cloudflare.** Please don't open Cloudflare
> support tickets about it; use GitHub Issues here. See the [Disclaimer](#disclaimer). For
> cloudflared itself, see
> [Cloudflare's documentation](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/).

It is the Kubernetes counterpart of the
[cloudflared Ansible role](https://github.com/talorh/cloudflared_ansible), with the same tunnel
model: a list of named tunnels, each remotely managed (token) or locally managed (credentials
JSON and ingress rules), with defaults every tunnel inherits.

## How it works

```mermaid
%%{init: {'themeVariables': {'background': 'transparent'}}}%%
flowchart TB
    subgraph people["👥 Users"]
        browser(["🌐 Browser<br/><small>any device · no client</small>"])
        device(["💻 Managed laptop<br/><small>Cloudflare One Client (WARP)</small>"])
    end

    idp[/"🔑 Identity provider<br/><small>Entra ID · Okta · Google</small>"/]

    subgraph cf["☁️ Cloudflare global network"]
        subgraph pubapps["Published applications"]
            access["🔒 Access<br/><small>DNS · WAF · SSO login</small>"]
            tw[["Tunnel <b>web</b><br/><small>public hostname<br/>app.example.com</small>"]]
        end
        subgraph privnet["Private network · replaces the VPN"]
            gateway["🛡️ Gateway<br/><small>network policy · device posture</small>"]
            tc[["Tunnel <b>corp</b><br/><small>CIDR route 10.0.0.0/16<br/>hostname route wiki.corp.example</small>"]]
        end
    end

    subgraph vpc["🏢 Your VPC or VNet · 10.0.0.0/16 · outbound connections only"]
        subgraph k8s["☸️ Kubernetes · AKS · EKS · GKE · OpenShift · self-managed"]
            subgraph ns["namespace cloudflared · Pod Security restricted"]
                subgraph za["zone a"]
                    w1["cloudflared-web<br/><small>pod · non-root · read-only</small>"]
                    k1["cloudflared-corp"]
                end
                subgraph zb["zone b"]
                    w2["cloudflared-web"]
                    k2["cloudflared-corp"]
                end
            end
            app[("Service web :8080<br/><small>namespace web</small>")]
            prom(["📈 Prometheus<br/><small>PodMonitor · optional</small>"])
        end
        subgraph priv["Private services · no cloudflared"]
            db[("PostgreSQL :5432")]
            ssh[("SSH :22")]
            wiki[("wiki :443")]
        end
    end

    vault[("🔐 Key Vault · Secrets Manager<br/>Secret Manager · Vault<br/><small>or a Kubernetes Secret</small>")]
    registry[("docker.io/cloudflare/cloudflared<br/><small>pin by digest</small>")]
    helm{{"⚙️ Helm or GitOps<br/><small>helm upgrade · Argo CD · Flux</small>"}}

    browser -->|HTTPS| access
    device ==>|"WARP · TCP · UDP · ICMP"| gateway
    idp -. SSO .- access
    idp -. "identity · enrolment" .- gateway
    access --> tw
    gateway --> tc
    tw -. ":7844" .- w1
    tw -. ":7844" .- w2
    tc -. ":7844" .- k1
    tc -. ":7844" .- k2
    w1 --> app
    w2 --> app
    k1 --> priv
    k2 --> priv
    helm -. "Kubernetes API" .- ns
    vault -. "CSI mount · read-only file" .- ns
    ns -. "image pull" .- registry
    prom -. ":2000 /metrics" .- ns

    classDef user fill:#1e293b,stroke:#0f172a,color:#ffffff
    classDef idpNode fill:#e0f2fe,stroke:#0284c7,color:#075985
    classDef edgeNode fill:#f38020,stroke:#c2410c,color:#ffffff,font-weight:bold
    classDef tunnel fill:#ffffff,stroke:#f38020,stroke-width:2px,color:#9a3412
    classDef connector fill:#fb923c,stroke:#c2410c,color:#ffffff
    classDef app fill:#ecfdf5,stroke:#10b981,color:#065f46
    classDef ctrl fill:#ede9fe,stroke:#7c3aed,color:#4c1d95
    classDef pkg fill:#f1f5f9,stroke:#475569,color:#1e293b
    classDef optional fill:#ffffff,stroke:#94a3b8,stroke-dasharray:4 3,color:#475569

    class browser,device user
    class idp idpNode
    class access,gateway edgeNode
    class tw,tc tunnel
    class w1,w2,k1,k2 connector
    class app,db,ssh,wiki app
    class helm ctrl
    class vault,registry pkg
    class prom optional

    style people fill:transparent,stroke:#94a3b8,color:#64748b
    style cf fill:transparent,stroke:#f38020,stroke-width:2px,color:#f38020
    style pubapps fill:transparent,stroke:#fdba74,color:#f38020
    style privnet fill:transparent,stroke:#fdba74,color:#f38020
    style vpc fill:transparent,stroke:#64748b,stroke-width:2px,color:#64748b
    style k8s fill:transparent,stroke:#326ce5,stroke-width:2px,color:#326ce5
    style ns fill:transparent,stroke:#94a3b8,color:#64748b
    style za fill:transparent,stroke:#cbd5e1,stroke-dasharray:4 3,color:#94a3b8
    style zb fill:transparent,stroke:#cbd5e1,stroke-dasharray:4 3,color:#94a3b8
    style priv fill:transparent,stroke:#86efac,stroke-dasharray:4 3,color:#10b981

    linkStyle 0 stroke:#1e293b,stroke-width:2px
    linkStyle 1 stroke:#1e293b,stroke-width:3px
    linkStyle 2,3 stroke:#0284c7,stroke-width:1.5px,stroke-dasharray:3 3
    linkStyle 4,5 stroke:#f38020,stroke-width:2px
    linkStyle 6,7,8,9 stroke:#f38020,stroke-width:2px,stroke-dasharray:6 4
    linkStyle 10,11,12,13 stroke:#10b981,stroke-width:2px
    linkStyle 14 stroke:#7c3aed,stroke-width:1.5px
    linkStyle 15,16 stroke:#475569,stroke-width:1.5px
    linkStyle 17 stroke:#94a3b8,stroke-width:1.5px,stroke-dasharray:2 4
```

Users reach your network two ways, through the same connectors:

- **Published applications:** a browser reaches `app.example.com` through tunnel `web`. An Access
  application in front of it can require an SSO login. Nothing is installed on the user's device.
- **Private network, replacing a VPN:** devices running the Cloudflare One Client (WARP) reach
  any TCP, UDP or ICMP service in `10.0.0.0/16`, or `wiki.corp.example`, through tunnel `corp`.
  Gateway checks identity and device posture first. The target hosts don't run cloudflared.

The chart runs the connectors. You set up the rest in Cloudflare: public hostnames, CIDR and
hostname routes, Split Tunnels, device enrolment, and Access and Gateway policies. Private
routing needs no chart setting; `ping` and `traceroute` need `icmpProxy`, which is on by
default. A locally managed tunnel used only for private routing still needs one ingress rule:
`- service: http_status:404`.

- **One tunnel, several pods:** each replica is a separate connector of the same tunnel, spread
  across zones and nodes, so losing a node or a zone leaves the tunnel up.
- **Several tunnels:** list them all. Each gets its own Deployment, config and secret, so a pod
  can read only its own tunnel's secret.
- **Origins outside the cluster:** point ingress rules or a private route at their VPC or VNet
  address. The pods reach them like any other pod does.
- **Where the secret comes from:** a cloud vault through the Secrets Store CSI Driver, a
  Kubernetes Secret you create, or your Helm values. See [Secrets](#secrets).

Connections are outbound only, so nothing needs a LoadBalancer, an Ingress or a public IP.

For each entry in `tunnels` the chart renders:

| Object | Name | Notes |
| --- | --- | --- |
| Deployment | `<release>-cloudflared-<name>` | `tunnelDefaults.replicas` connector pods, spread across zones and nodes |
| ConfigMap | same | The tunnel's `config.yaml`. Changing it rolls the pods |
| Secret | same | Only when the token or credentials come from `tunnelTokens` or `tunnelCredentials` |
| PodDisruptionBudget | same | `maxUnavailable: 1`, so drains keep the tunnel up |
| Service, PodMonitor | same | Optional, for metrics |

Once per release: a ServiceAccount with no API token, an optional NetworkPolicy, and on
OpenShift with an SCC other than `restricted-v2`, a Role and RoleBinding that let the service
account use it.

cloudflared runs as `cloudflared --no-autoupdate --config <file> tunnel run`. The token or
credentials are mounted as a file with mode `0440` and never appear in the environment or
arguments. Nothing needs to reach the pods except the kubelet's probes and, if you want them,
metrics scrapes.

A tunnel with a token is **remotely managed**: you set its hostnames in the Cloudflare
dashboard. A tunnel with credentials JSON and `ingress` rules is **locally managed**: the chart
writes the rules into the ConfigMap and checks them with `cloudflared tunnel ingress validate`
in an init container.

## Requirements

| Where | Needs |
| --- | --- |
| Your machine or pipeline | Helm and `kubectl`. CI tests Helm 4.2 |
| Cluster | Kubernetes 1.27+, Linux nodes |
| Cloudflare | A token per remotely managed tunnel, or credentials JSON per locally managed one, from the Zero Trust dashboard or `cloudflared tunnel create` |
| `secretProviderClass` | The [Secrets Store CSI Driver](https://secrets-store-csi-driver.sigs.k8s.io/) and your vault's provider |
| `metrics.podMonitor` | The Prometheus Operator CRDs, or OpenShift user workload monitoring |
| `networkPolicy` | A CNI that enforces NetworkPolicy |

| Platform | Versions | Notes |
| --- | --- | --- |
| Kubernetes, self-managed | 1.27+ | kubeadm, k3s, RKE2, Talos and others. See [Kubernetes](#kubernetes) |
| AKS | 1.27+ | Key Vault through the `azure-keyvault-secrets-provider` add-on. NetworkPolicy needs Azure Network Policy Manager, Cilium or Calico |
| EKS | 1.27+ | Secrets Manager through ASCP. NetworkPolicy needs network policy turned on in the VPC CNI |
| GKE | 1.27.14-gke.1042001+ | Standard and Autopilot. Secret Manager through the GKE add-on. Autopilot and Dataplane V2 enforce NetworkPolicy |
| OpenShift | 4.11+ | `restricted-v2` SCC. `openshift.io/required-scc` is honoured from 4.17 |

Architectures: linux/amd64 and linux/arm64, the platforms Cloudflare publishes the image for.

Pods and nodes must reach:

| Destination | Port | From | When |
| --- | --- | --- | --- |
| `region1.v2.argotunnel.com`, `region2.v2.argotunnel.com` | TCP and UDP 7844 | Pods | Always |
| `us-region1.v2.argotunnel.com`, `us-region2.v2.argotunnel.com` | TCP and UDP 7844 | Pods | `region: us` |
| `api.cloudflare.com` | TCP 443 | Pods | Optional, per Cloudflare's firewall guide. The NetworkPolicy allows 443 to `edgeCidrs` |
| `docker.io` or your mirror | TCP 443 | Nodes | Image pulls |
| Your vault's endpoint | TCP 443 | Nodes (CSI provider) | `secretProviderClass` |

See Cloudflare's [firewall guide](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/configure-tunnels/tunnel-with-firewall/)
for SNI-filtering firewalls.

## Quick start

1. Get the tunnel's token from the dashboard (Networks > Tunnels > your tunnel > Install
   connector) or with `cloudflared tunnel token <name>`. Save it to a file.

2. Create the namespace and a Secret holding the token:

   ```sh
   kubectl create namespace cloudflared
   kubectl -n cloudflared create secret generic web-tunnel --from-file=token=./web.token
   rm ./web.token
   ```

3. Write a values file:

   ```yaml
   platform: kubernetes   # or openshift. auto also works with helm install.
   tunnels:
     - name: web
       existingSecret:
         name: web-tunnel
   ```

4. Install:

   ```sh
   helm install cloudflared ./charts/cloudflared -n cloudflared -f values.yaml
   kubectl -n cloudflared get pods -l app.kubernetes.io/instance=cloudflared
   ```

A pod reports ready once it holds at least one edge connection. The tunnel shows as healthy in
the dashboard with one connector per pod.

For self-managed clusters, AKS, EKS, GKE and OpenShift, start from the files in
[examples](examples) and the platform sections below.

## Tunnels

A tunnel **with** `ingress` is locally managed: the routes live in the chart, and it needs a
`tunnelId` and the credentials JSON. A tunnel **without** `ingress` is remotely managed: its
routes live in the Cloudflare dashboard, and it needs a token.

```yaml
tunnelDefaults:
  replicas: 2
  loglevel: info

tunnels:
  # Remotely managed. Token from a Secret you create.
  - name: web
    existingSecret:
      name: web-tunnel          # key defaults to token

  # Locally managed. The last rule must match everything.
  - name: intranet
    tunnelId: 11111111-2222-4333-8444-555555555555
    replicas: 3
    existingSecret:
      name: intranet-tunnel     # key defaults to credentials.json
    originRequest:
      connectTimeout: 10s
    ingress:
      - hostname: wiki.example.net
        service: http://wiki.intranet.svc.cluster.local:8080
      - service: http_status:404

  # Kept, scaled to zero.
  - name: paused
    enabled: false
    existingSecret:
      name: paused-tunnel
```

A tunnel's own key replaces the default whole. Maps such as `tags`, `originRequest` and
`resources` are not merged with `tunnelDefaults`.

The chart checks its input before rendering anything and fails with a message naming the
tunnel. It checks names, duplicate names, exactly one secret source, token and credentials
shape, a token on a locally managed tunnel, a missing `tunnelId`, a last ingress rule that
doesn't match everything, post-quantum over HTTP/2, unknown keys and object names over 63
characters. Locally managed tunnels also run `cloudflared tunnel ingress validate` in an init
container, so a bad rule fails the rollout rather than the running connectors.

### Tunnel keys

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `name` | str | required | Lower-case letters, digits and hyphens; at most 50 characters; unique. Object name suffix and key in `tunnelTokens` and `tunnelCredentials` |
| `enabled` | bool | `true` | `false` scales the tunnel to zero and keeps its objects |
| `replicas` | int | `2` | Connector pods. Each is a separate connector of the same tunnel |
| `tunnelId` | str | `TunnelID` from `tunnelCredentials` | Locally managed tunnel UUID |
| `ingress` | list of map | none | Locally managed ingress rules, as in cloudflared's `config.yaml`. The last must match everything |
| `existingSecret.name`, `.key` | str | none | A Secret you create. Key defaults to `token` or `credentials.json` |
| `secretProviderClass.name`, `.file`, `.driver` | str | none | A SecretProviderClass. File defaults to `token` or `credentials.json`; set it if your `objectAlias` or `path` differs. Driver defaults to `secretsStoreCsi.driver` |
| `protocol` | str | `auto` | `auto`, `quic` or `http2` |
| `postQuantum` | bool | `true` | Require post-quantum key agreement. Needs QUIC, so not `http2` |
| `edgeIpVersion` | str | `auto` | `auto`, `"4"` or `"6"` |
| `region` | str | global | Edge region, for example `us` |
| `loglevel` | str | `info` | `debug`, `info`, `warn`, `error` or `fatal` |
| `gracePeriod` | str | `30s` | Drain time on SIGTERM. Keep below `terminationGracePeriodSeconds` (45) |
| `tags` | map | none | Tags reported with the connector |
| `originRequest` | map | none | Default `originRequest` for every ingress rule of a locally managed tunnel |
| `extraConfig` | map | none | Further `config.yaml` settings, merged last |
| `resources` | map | 100m CPU and 128Mi requested, 512Mi limit | Container resources |

`replicas` and `protocol` through `resources` default from `tunnelDefaults`.

## Secrets

Each tunnel takes its token or credentials from exactly one source:

| Source | Where the secret lives | Use it for |
| --- | --- | --- |
| `secretProviderClass` | Azure Key Vault, AWS Secrets Manager, Google Secret Manager, Vault or another CSI provider. Mounted straight into the pod. | Production on AKS, EKS and GKE. |
| `existingSecret` | A Secret you create, by hand, with External Secrets Operator or Sealed Secrets. | Production anywhere, OpenShift especially. |
| `tunnelTokens`, `tunnelCredentials` | Your Helm values. The chart creates the Secret. | Trials and pipelines that already inject secrets into values. |

With `tunnelTokens` and `tunnelCredentials` the secret is also stored in the Helm release
record and shown by `helm get values`. Pass them from an encrypted values file (helm-secrets,
SOPS) or `--set-file`, never from a committed plaintext file. Both accept a map or the same map
as a JSON string, so AAP and other injectors that pass JSON work as they do with the Ansible
role:

```sh
helm upgrade --install cloudflared ./charts/cloudflared -n cloudflared -f values.yaml \
  --set-file tunnelTokens.web=./web.token
```

Rotating a token in an `existingSecret` or vault doesn't restart the pods. Run
`kubectl rollout restart deploy/<release>-cloudflared-<name>` after rotating. Secrets the chart
holds roll the pods by themselves on `helm upgrade`.

## Kubernetes

[examples/kubernetes.yaml](examples/kubernetes.yaml) suits a cluster you run yourself, such as
kubeadm, k3s, RKE2 or Talos. It reads the token from a Secret you create and sends metrics to
kube-prometheus-stack. Nothing in the chart depends on a cloud.

- **Platform.** Set `platform: kubernetes`. `auto` also picks it on any cluster without the
  OpenShift API.
- **Secrets.** Use `existingSecret`, filled by hand, External Secrets Operator or Sealed
  Secrets. For HashiCorp Vault or another CSI provider, use `secretProviderClass` with the
  upstream Secrets Store CSI Driver.
- **Pod Security.** The pods meet `restricted`, so you can enforce it on the namespace:
  `kubectl label namespace cloudflared pod-security.kubernetes.io/enforce=restricted`.
- **NetworkPolicy.** It needs a CNI that enforces it, such as Calico, Cilium or the policy
  controller built into k3s. Flannel on its own accepts the policy and ignores it.
- **Zones.** Bare-metal nodes often have no `topology.kubernetes.io/zone` label, which leaves
  nothing to spread across by zone. Keep `topologySpread.zone` at `ScheduleAnyway` there.
- **Metrics.** kube-prometheus-stack only selects PodMonitors labelled with its release name,
  so set `metrics.podMonitor.labels.release` to it, as the example does. Allow its namespace in
  `networkPolicy.metricsFrom`.

## AKS

[examples/aks.yaml](examples/aks.yaml) reads the token from Azure Key Vault through the Secrets
Store CSI Driver add-on, with Microsoft Entra Workload ID.

1. Turn on the add-on and the OIDC issuer:

   ```sh
   az aks enable-addons -g <rg> -n <cluster> --addons azure-keyvault-secrets-provider
   az aks update -g <rg> -n <cluster> --enable-oidc-issuer
   ```

2. Store the token in Key Vault as a secret, for example `cloudflared-web-token`.

3. Create a user-assigned managed identity, give it the **Key Vault Secrets User** role on the
   vault, and add a federated credential for the chart's service account:

   ```sh
   ISSUER=$(az aks show -g <rg> -n <cluster> --query oidcIssuerProfile.issuerUrl -o tsv)
   az identity federated-credential create --name cloudflared \
     --identity-name <identity> -g <rg> --issuer "$ISSUER" \
     --subject system:serviceaccount:cloudflared:cloudflared
   ```

4. Create the SecretProviderClass in the release namespace. `objectAlias: token` makes the
   provider write the file the chart reads:

   ```yaml
   apiVersion: secrets-store.csi.x-k8s.io/v1
   kind: SecretProviderClass
   metadata:
     name: cloudflared-web
     namespace: cloudflared
   spec:
     provider: azure
     parameters:
       usePodIdentity: "false"
       clientID: <identity client ID>
       keyvaultName: <vault name>
       tenantId: <tenant ID>
       objects: |
         array:
           - |
             objectName: cloudflared-web-token
             objectType: secret
             objectAlias: token
   ```

5. Install with the example:

   ```sh
   helm install cloudflared ./charts/cloudflared -n cloudflared -f examples/aks.yaml
   ```

The kubelet requests the service account token for the CSI mount, so the service account needs
no `azure.workload.identity/client-id` annotation and the pods need no
`azure.workload.identity/use` label. The example fixes the service account name at
`cloudflared` to match the federated credential's subject, spreads three replicas across zones
with `DoNotSchedule`, and turns on the NetworkPolicy with egress to an origin namespace. Change
`extraEgress` to match your origins.

## EKS

[examples/eks.yaml](examples/eks.yaml) reads the token from AWS Secrets Manager through the
Secrets Store CSI Driver and the AWS provider (ASCP), with EKS Pod Identity.

1. Install the Secrets Store CSI Driver and ASCP, and the EKS Pod Identity Agent add-on. See
   [Use AWS Secrets and Configuration Provider CSI with Pod Identity](https://docs.aws.amazon.com/secretsmanager/latest/userguide/ascp-pod-identity-integration.html).

2. Store the token in Secrets Manager as a plaintext secret, for example `cloudflared/web`.

3. Create an IAM role that trusts `pods.eks.amazonaws.com` (`sts:AssumeRole` and
   `sts:TagSession`) and allows `secretsmanager:GetSecretValue` and
   `secretsmanager:DescribeSecret` on that secret only. Associate it with the service account:

   ```sh
   aws eks create-pod-identity-association --cluster-name <cluster> \
     --namespace cloudflared --service-account cloudflared --role-arn <role ARN>
   ```

4. Create the SecretProviderClass:

   ```yaml
   apiVersion: secrets-store.csi.x-k8s.io/v1
   kind: SecretProviderClass
   metadata:
     name: cloudflared-web
     namespace: cloudflared
   spec:
     provider: aws
     parameters:
       region: <region>
       usePodIdentity: "true"
       objects: |
         - objectName: cloudflared/web
           objectType: secretsmanager
           objectAlias: token
   ```

5. Install with the example:

   ```sh
   helm install cloudflared ./charts/cloudflared -n cloudflared -f examples/eks.yaml
   ```

For IRSA instead of Pod Identity, put the role ARN under `serviceAccount.annotations` as
`eks.amazonaws.com/role-arn` and drop `usePodIdentity`. On IPv6 clusters set
`tunnelDefaults.edgeIpVersion: "6"`. In a private cluster, the VPC needs an STS endpoint for
ASCP.

## GKE

[examples/gke.yaml](examples/gke.yaml) reads the token from Google Secret Manager through
GKE's managed Secret Manager add-on, with Workload Identity Federation for GKE. It works on
Autopilot and Standard clusters running GKE 1.27.14-gke.1042001 or later.

1. Turn on the add-on. Autopilot has Workload Identity Federation already. On Standard, also
   pass `--workload-pool=<project ID>.svc.id.goog` if the cluster doesn't have it:

   ```sh
   gcloud container clusters update <cluster> --location <location> --enable-secret-manager
   ```

2. Store the token in Secret Manager:

   ```sh
   gcloud secrets create cloudflared-web-token --data-file=./web.token
   rm ./web.token
   ```

3. Let the chart's service account read that secret, and nothing else:

   ```sh
   gcloud secrets add-iam-policy-binding cloudflared-web-token \
     --role=roles/secretmanager.secretAccessor \
     --member=principal://iam.googleapis.com/projects/<project number>/locations/global/workloadIdentityPools/<project ID>.svc.id.goog/subject/ns/cloudflared/sa/cloudflared
   ```

4. Create the SecretProviderClass. `path: token` makes the add-on write the file the chart
   reads:

   ```yaml
   apiVersion: secrets-store.csi.x-k8s.io/v1
   kind: SecretProviderClass
   metadata:
     name: cloudflared-web
     namespace: cloudflared
   spec:
     provider: gke
     parameters:
       secrets: |
         - resourceName: projects/<project ID>/secrets/cloudflared-web-token/versions/latest
           path: token
   ```

5. Install with the example:

   ```sh
   helm install cloudflared ./charts/cloudflared -n cloudflared -f examples/gke.yaml
   ```

Notes:

- **Driver.** The add-on registers `secrets-store-gke.csi.k8s.io`, not the upstream
  `secrets-store.csi.k8s.io`, so the example sets `secretsStoreCsi.driver`. If you run the
  upstream driver with the Google provider (`provider: gcp`) instead, leave it at the default.
- **Identity.** The IAM binding names the service account directly, so it needs no
  `iam.gke.io/gcp-service-account` annotation. On Standard clusters where some node pools
  don't run the GKE metadata server, add `iam.gke.io/gke-metadata-server-enabled: "true"` to
  `nodeSelector`, keeping `kubernetes.io/os: linux`. Autopilot rejects that selector.
- **Autopilot.** The pods already meet Autopilot's rules: `RuntimeDefault` seccomp, no added
  capabilities and only the safe sysctl `net.ipv4.ping_group_range`. ICMP proxying uses
  unprivileged ICMP sockets, so Autopilot dropping `NET_RAW` doesn't affect it. On clusters
  that support bursting (1.30.2-gke.1394000 and later), the default 100m CPU and 128Mi
  requests stand. Older clusters raise them to Autopilot's minimums.
- **NetworkPolicy.** Autopilot and Dataplane V2 clusters always enforce it. On a Standard
  cluster without Dataplane V2, turn on network policy enforcement first. Under Dataplane V2,
  `ipBlock` rules never match pod addresses, so allow in-cluster origins in `extraEgress` by
  namespace or pod selector, as the example does.
- **Rotation.** `--enable-secret-manager-rotation` updates the mounted file, but cloudflared
  reads the token only at start. Restart the Deployment after rotating, as on other clusters.

## OpenShift

[examples/openshift.yaml](examples/openshift.yaml) runs two tunnels under `restricted-v2`, with
metrics in user workload monitoring.

- **Platform.** `platform: auto` detects OpenShift from the `security.openshift.io/v1` API.
  That works with `helm install` and `helm upgrade`, but not with `helm template` or a GitOps
  tool rendering offline, so set `platform: openshift` there.
- **SCC.** Under `restricted-v2` (the default) the chart leaves `runAsUser`, `runAsGroup` and
  `fsGroup` out, so the SCC assigns a UID from the namespace's range. The pods need no extra
  RBAC, and cloudflared runs fine under any UID. The pods also carry
  `openshift.io/required-scc`, which OpenShift 4.17 and later honour, so a more permissive SCC
  can't admit them by accident.
- **Another SCC.** Set `openshift.scc` to, for example, `nonroot-v2` to keep the image's own
  UID 65532. The chart then creates a Role and RoleBinding granting `use` of that SCC to its
  service account. Installing it needs permission to create Roles in the namespace.
- **ICMP.** `icmpProxy` sets the namespaced sysctl `net.ipv4.ping_group_range` to the pod's
  group, so cloudflared can proxy ping and traceroute to private networks. Under
  `restricted-v2` that group is 0. No SCC change is needed.
- **Secrets.** Use `existingSecret`, or `secretProviderClass` with the Secrets Store CSI Driver
  Operator. `restricted-v2` allows CSI volumes.
- **DNS.** The NetworkPolicy allows port 5353 as well as 53, as OpenShift's resolvers listen on
  5353 behind the DNS service.
- **Metrics.** Turn on user workload monitoring
  (`enableUserWorkload: true` in the `cluster-monitoring-config` ConfigMap), then set
  `metrics.podMonitor.enabled: true` and allow `openshift-user-workload-monitoring` in
  `networkPolicy.metricsFrom`, as the example does.

## Metrics and health

cloudflared serves `/ready` and `/metrics` on `metrics.port` (2000). The startup, readiness and
liveness probes all use `/ready`, which returns 200 once the connector holds an edge
connection. Pods that can't connect, for example because the token is wrong, fail the startup
probe after 60 seconds and restart with back-off.

- `metrics.service.enabled` adds a ClusterIP Service per tunnel for scrapers without the
  Prometheus Operator.
- `metrics.podMonitor.enabled` adds a PodMonitor per tunnel.

Set a probe to `{}` to turn it off.

## Running from GitOps

- **Argo CD:** an Application with this repository as the source, `path: charts/cloudflared`
  and your values under `helm.valueFiles` or `helm.valuesObject`.
- **Flux:** a `GitRepository` for this repository and a `HelmRelease` with
  `chart.spec.chart: ./charts/cloudflared`.
- **Platform:** set `platform` explicitly, so the render doesn't depend on which APIs the tool
  tells Helm about.
- **Secrets:** use `existingSecret` filled by External Secrets Operator or Sealed Secrets, or
  `secretProviderClass`. Keep tokens out of the Git repository the tool reads.

## Security

- **Pods:** meet Pod Security `restricted` and OpenShift `restricted-v2`: non-root, read-only
  root filesystem, all capabilities dropped, no privilege escalation, `RuntimeDefault` seccomp,
  no service account token and no service links. `/tmp` is a 16Mi in-memory volume.
- **Secrets:** each tunnel has its own Deployment and its own Secret, so a pod can read only its
  own tunnel's secret. The secret is a `0440` file, never in the environment or arguments,
  because cloudflared logs its environment. A pre-commit hook and the CI job reject plaintext
  tokens and `TunnelSecret` values in any YAML file outside the chart's tests. See
  [Secrets](#secrets) for secrets held in Helm values.
- **NetworkPolicy:** with `networkPolicy.enabled`, the pods accept no ingress except from
  `metricsFrom` to the metrics port. The kubelet's probes come from the node, which common
  CNIs always allow; check yours if probes start failing. Egress is limited to DNS, the edge on
  7844 TCP and UDP, 443 TCP, and the rules you add in `extraEgress`. A locally managed tunnel
  can't reach in-cluster origins until you add them there. `edgeCidrs` defaults to everywhere.
  To narrow it, use the ranges on Cloudflare's firewall page, and check that your CNI enforces
  `ipBlock` on egress.
- **Images:** the image defaults to `docker.io/cloudflare/cloudflared:<appVersion>`. Set
  `image.digest` to pin it. Cloudflare supports cloudflared releases for a year, so upgrade the
  chart or `image.tag` at least that often.
- `--no-autoupdate` is always set.

**Protect the metrics port.** cloudflared binds it on the pod address so the kubelet can probe
it, and it serves more than metrics, with no authentication:

| Path | Returns |
| --- | --- |
| `/ready`, `/healthcheck` | Connection state and connector ID |
| `/metrics` | Prometheus metrics |
| `/config` | The tunnel's current ingress rules, including origin addresses |
| `/diag/tunnel`, `/diag/system`, `/diag/configuration` | Tunnel ID, connector ID, pod addresses, version and flags |
| `/debug/pprof/` | Go profiles. CPU profiles and traces cost CPU while they run |

None of them return the token or credentials. Even so, keep the port inside the cluster. Don't
expose the metrics Service through a LoadBalancer or Ingress, and turn on `networkPolicy` with
`metricsFrom` limited to your monitoring namespace.

## Common tasks

| To | Do |
| --- | --- |
| Add a tunnel | Add it to `tunnels` with its secret source, then `helm upgrade` |
| Pause a tunnel | `enabled: false`. The Deployment scales to zero; its objects stay |
| Remove a tunnel | Delete it from `tunnels`, then `helm upgrade`. Its objects are removed |
| Rotate a token | Update the Secret or vault, then `kubectl rollout restart deploy/<release>-cloudflared-<name>`. With `tunnelTokens`, `helm upgrade` rolls the pods |
| Upgrade cloudflared | Set `image.tag` or upgrade the chart. Pods roll one at a time with a surge of one, so the tunnel keeps a connector |
| Debug a tunnel | `loglevel: debug` on the tunnel or in `tunnelDefaults`, then `kubectl logs deploy/<release>-cloudflared-<name>` |
| Render offline | `helm template ... --set platform=kubernetes` (or `openshift`) |
| Remove everything | `helm uninstall <release> -n <namespace>`. Secrets and SecretProviderClasses you created stay |

Removing a tunnel from the cluster leaves it in Cloudflare. Delete it there separately.

## Troubleshooting

Start with `kubectl -n <namespace> logs deploy/<release>-cloudflared-<name>` and
`kubectl -n <namespace> describe pod <pod>`.

| Symptom | Fix |
| --- | --- |
| `Register tunnel error ... Failed to get tunnel`, or `Unauthorized` | Wrong, revoked or truncated token, or credentials for another tunnel, or the tunnel was deleted. Replace the secret |
| Pods fail the startup probe and restart | Open TCP and UDP 7844 to the edge. TCP only: `protocol: http2`, `postQuantum: false` |
| Pod stuck in `Init`, `validate-ingress` failing | Fix the ingress rule that `kubectl logs <pod> -c validate-ingress` names |
| Pod stuck in `ContainerCreating` with a `secrets-store` mount error | Check the SecretProviderClass name and namespace, the identity binding and the vault permission. `kubectl describe pod` shows the provider's error |
| `driver name ... not found in the list of registered CSI drivers` | Set `secretsStoreCsi.driver` to the installed driver: `secrets-store-gke.csi.k8s.io` for GKE's add-on, `secrets-store.csi.k8s.io` everywhere else |
| `unable to validate against any security context constraint` | On OpenShift, set `platform: openshift`, or grant the service account the SCC in `openshift.scc` |
| A locally managed tunnel returns 502 for every request | With `networkPolicy` on, allow the origin in `extraEgress` |
| `helm template` renders Kubernetes settings for an OpenShift cluster | `platform: auto` can't see the cluster offline. Set it explicitly |
| Chart fails with "needs exactly one secret source" | Give the tunnel one of `tunnelTokens`, `tunnelCredentials`, `existingSecret` or `secretProviderClass` |
| Chart fails with "protocol http2 cannot carry post-quantum" | Set `postQuantum: false` on that tunnel, or use `quic` or `auto` |

## Values

`values.schema.json` is the source of truth; Helm rejects a typo before rendering.
`values.yaml` comments every key.

| Key | Default | Description |
| --- | --- | --- |
| `platform` | `auto` | `auto`, `kubernetes` or `openshift`. `auto` detects OpenShift from the `security.openshift.io/v1` API |
| `openshift.scc` | `restricted-v2` | SCC the pods require. Any other creates a Role and RoleBinding granting `use` |
| `image.registry` | `docker.io` | Image registry |
| `image.repository` | `cloudflare/cloudflared` | Image repository |
| `image.tag` | chart `appVersion` | cloudflared release |
| `image.digest` | `""` | `sha256:...`. Takes precedence over the tag |
| `image.pullPolicy` | `IfNotPresent` | `Always`, `IfNotPresent` or `Never` |
| `imagePullSecrets` | `[]` | Pull secrets for a private mirror |
| `nameOverride`, `fullnameOverride` | `""` | Override the chart name or the object name prefix |
| `serviceAccount.create` | `true` | Create the service account |
| `serviceAccount.name` | full name | Service account name. Fix it when a cloud identity binding names it |
| `serviceAccount.annotations`, `.labels` | `{}` | For example `eks.amazonaws.com/role-arn` for IRSA |
| `tunnelDefaults` | see [Tunnel keys](#tunnel-keys) | Settings every tunnel inherits |
| `tunnels` | `[]` | Tunnels to run. See [Tunnels](#tunnels) |
| `tunnelTokens` | `{}` | Tokens keyed by tunnel name, map or JSON string |
| `tunnelCredentials` | `{}` | Credentials JSON keyed by tunnel name, map or JSON string |
| `secretsStoreCsi.driver` | `secrets-store.csi.k8s.io` | CSI driver for `secretProviderClass` volumes. See [GKE](#gke) |
| `metrics.port` | `2000` | Port for `/ready` and `/metrics` |
| `metrics.service.enabled` | `false` | A ClusterIP Service per tunnel |
| `metrics.service.annotations` | `{}` | Annotations on that Service |
| `metrics.podMonitor.enabled` | `false` | A PodMonitor per tunnel |
| `metrics.podMonitor.interval`, `.scrapeTimeout` | `30s`, `10s` | Scrape timing |
| `metrics.podMonitor.labels` | `{}` | For example `release: kube-prometheus-stack` |
| `icmpProxy` | `true` | Set `net.ipv4.ping_group_range` so cloudflared can proxy ICMP |
| `validateIngress` | `true` | Run `cloudflared tunnel ingress validate` in an init container |
| `podDisruptionBudget.enabled` | `true` | A PodDisruptionBudget per tunnel |
| `podDisruptionBudget.maxUnavailable` | `1` | Pods a drain may take down at once |
| `topologySpread.enabled` | `true` | Spread each tunnel's pods |
| `topologySpread.zone`, `.node` | `ScheduleAnyway` | `ScheduleAnyway` or `DoNotSchedule`, across zones and nodes |
| `terminationGracePeriodSeconds` | `45` | Keep above `gracePeriod` |
| `updateStrategy` | rolling, surge 1, unavailable 0 | Deployment strategy |
| `podSecurityContext` | non-root, UID and GID 65532, `RuntimeDefault` seccomp | IDs are left out under `restricted` SCCs. Change with care |
| `securityContext` | read-only root, no escalation, all capabilities dropped | Change with care |
| `startupProbe`, `readinessProbe`, `livenessProbe` | `/ready` | `{}` turns a probe off |
| `networkPolicy.enabled` | `false` | One NetworkPolicy for the release |
| `networkPolicy.edgeCidrs` | `[0.0.0.0/0, ::/0]` | Destinations for 7844 and 443 |
| `networkPolicy.metricsFrom` | `[]` | Peers allowed to the metrics port |
| `networkPolicy.extraEgress` | `[]` | Egress rules to your origins |
| `podAnnotations`, `podLabels`, `commonLabels` | `{}` | Extra metadata |
| `priorityClassName` | `""` | Pod priority class |
| `nodeSelector` | `kubernetes.io/os: linux` | Node selector |
| `tolerations`, `affinity` | empty | Scheduling |
| `dnsPolicy`, `dnsConfig` | empty | DNS settings |
| `extraVolumes`, `extraVolumeMounts` | `[]` | For example an origin CA bundle for `originRequest.caPool` |

### Coming from the Ansible role

| Ansible | Helm |
| --- | --- |
| `cloudflared_tunnels` | `tunnels` |
| `cloudflared_tunnel_defaults` | `tunnelDefaults` |
| `cloudflared_tunnel_tokens` | `tunnelTokens`, or better `existingSecret` / `secretProviderClass` |
| `cloudflared_tunnel_credentials` | `tunnelCredentials`, or better `existingSecret` / `secretProviderClass` |
| `cloudflared_version` | `image.tag` |
| `cloudflared_icmp_proxy` | `icmpProxy` |
| `cloudflared_metrics_base_port` | `metrics.port`. Every pod has its own address, so all tunnels share one port. |
| `cloudflared_verify_ready` | The startup and readiness probes. |
| `cloudflared_udp_buffer_size` | Not set by the chart. `net.core.rmem_max` is a node sysctl; set it on the nodes if you need it. |

## Contributing

Read [AGENTS.md](AGENTS.md) for the standards and the checks that must pass. Run these before
opening a pull request. CI runs the same, plus kubeconform in strict mode on
every rendered example.

```sh
yamllint .
helm lint --strict charts/cloudflared
for f in examples/*.yaml; do helm lint --strict charts/cloudflared -f "$f"; done
helm unittest charts/cloudflared
```

The unit tests in `charts/cloudflared/tests` use fake tokens and credentials for a tunnel that
doesn't exist. [pre-commit](https://pre-commit.com/) runs the same checks and the plaintext
secret check before each commit.

A new value goes in `values.yaml`, `values.schema.json` and the [Values](#values) table. A new
tunnel key also goes in `tunnelSettings` in the schema and the [Tunnel keys](#tunnel-keys)
table.

## Disclaimer

This is an unofficial, community-maintained project. It is **not** an official
Cloudflare product, and it is **not supported by Cloudflare** (including
Cloudflare Support and Customer Success). Please don't open Cloudflare support
tickets about this repository. Use GitHub Issues here instead.

All code and information provided in this repository is made available on an
"as-is" basis with the express understanding that Cloudflare has no obligation
to monitor, control, maintain or otherwise update the materials. Your use of
this repository is at your own discretion and risk. Cloudflare makes no claims
or promises about the quality, accuracy, or reliability of the code, or its
safety or security. Cloudflare is not liable to you for any loss or damage that
might arise from your use of this repository.

"Cloudflare" and "cloudflared" are trademarks of Cloudflare, Inc. This project
is not affiliated with or endorsed by Cloudflare, Inc.

## Licence

- This chart: MIT. See [LICENSE](LICENSE).
- cloudflared: Apache 2.0, from [cloudflare/cloudflared](https://github.com/cloudflare/cloudflared).
  The chart pulls Cloudflare's published image. This repository does not contain or
  redistribute it.
