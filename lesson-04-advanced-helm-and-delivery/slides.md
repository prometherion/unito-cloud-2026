---
theme: seriph
title: Devops e Automazione
info: Lesson 4 of 6 — Helm & Operators
class: text-center
highlighter: shiki
transition: slide-left
mdc: true
---

# Lesson 4
## Advanced Helm & Delivery Patterns

4 hours · taking charts to production with Flux

---

# Where we left off

End of Lesson 3, you can write a chart. Real life still has four unanswered questions:

<v-clicks>

- How do you ship the same chart to `dev`, `staging`, `prod` without copy-paste?
- Where do secret values *really* live? Not in git, not in plain Secrets.
- How do you deploy on every push to a git branch, without humans?
- When someone hand-edits a Deployment, how is it noticed and reverted?

</v-clicks>

<v-click>

Today's four hours answer those four questions.

</v-click>

---

# Today

Four hours, three blocks:

<v-clicks>

- **Block 1 (≈85 min)** — Library & umbrella charts · multi-environment patterns.
- **Block 2 (≈75 min)** — Secrets management · GitOps with Flux · CI/CD for charts.
- **Block 3 (≈70 min)** — Hands-on: Flux on `kind`, two-env delivery of the Lesson 3 chart.

</v-clicks>

This is the lesson where Helm stops being a tool and becomes a platform piece.

---
layout: two-cols
---

# Agenda

::right::

1. Library charts
2. Umbrella charts
3. Multi-environment patterns

*— break —*

4. Secrets management
5. GitOps with Flux
6. CI/CD for charts
7. Where Helm stops

*— break —*

8. **Hands-on:** Flux on `kind`
9. Wrap-up

---
layout: section
---

# Part 1
## Library charts

≈ 20 minutes

---

# Two kinds of chart

```yaml
# Chart.yaml
type: application   # default — renders manifests, you install it
# vs
type: library       # renders nothing — only provides templates to inherit
```

<v-clicks>

- Application chart: produces objects when installed.
- Library chart: a toolkit of partials that *other charts* `include`.
- A library chart is never installed directly. Trying to install one is an error.

</v-clicks>

---

# Why a library

You'll write twenty charts in this org. They all need:

<v-clicks>

- The same `app.kubernetes.io/*` labels.
- The same Deployment skeleton with probes, resources, image-pull secrets.
- The same security context defaults.
- The same Service+Ingress dance.

</v-clicks>

<v-click>

Inlining this in twenty `_helpers.tpl` files is a maintenance disaster. A library chart factors it out.

</v-click>

---

# Bitnami's `common` library

The reference implementation — used by every Bitnami chart:

```yaml
# Chart.yaml of your chart
apiVersion: v2
name: myapp
version: 1.0.0
dependencies:
- name: common
  repository: oci://registry-1.docker.io/bitnamicharts
  tags:
  - bitnami-common
  version: 2.x.x
```

<v-clicks>

- It ships dozens of opinionated partials.
- `helm dependency update` vendors it into `charts/`.
- You then `include "common.names.fullname" .` from your templates.

</v-clicks>

---

# A minimal library chart

`templates/_deployment.tpl`:

```yaml
{{- define "myorg.deployment" -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "myorg.fullname" . }}
  labels: {{- include "myorg.labels" . | nindent 4 }}
spec:
  replicas: {{ .Values.replicaCount | default 1 }}
  selector:
    matchLabels: {{- include "myorg.selectorLabels" . | nindent 6 }}
  template:
    metadata:
      labels: {{- include "myorg.selectorLabels" . | nindent 8 }}
    spec:
      containers:
      - name: app
        image: {{ .Values.image | quote }}
        ports:
        - containerPort: {{ .Values.port | default 8080 }}
{{- end }}
```

Consumer chart's `templates/deployment.yaml`:

```yaml
{{- include "myorg.deployment" . }}
```

<v-click>

The consumer chart is now three lines per resource type.

</v-click>

---
layout: section
---

# Part 2
## Umbrella charts

≈ 15 minutes

---

# What an umbrella is

A chart that has **only** dependencies and a few thin glue templates.

```yaml
# umbrella/Chart.yaml
apiVersion: v2
name: shop-platform
version: 1.0.0
dependencies:
- { name: api,      repository: oci://ghcr.io/our/charts, version: 1.2.0 }
- { name: web,      repository: oci://ghcr.io/our/charts, version: 0.9.4 }
- { name: postgres, repository: oci://registry-1.docker.io/bitnamicharts, version: 16.x }
- { name: redis,    repository: oci://registry-1.docker.io/bitnamicharts, version: 19.x }
```

```bash
helm install shop ./umbrella -n shop
```

One chart, four components, one release.

---

# When umbrellas help

<v-clicks>

- A *platform* offering: "deploy our stack" with one command.
- Bundling vendored dependencies (DB, cache) for environments without managed services.
- Atomic rollouts: bump the umbrella version, every subchart upgrades together.

</v-clicks>

---

# When umbrellas hurt

<v-clicks>

- Each subchart loses its own release lifecycle. Independent deployment becomes impossible.
- Subchart releases live *under the umbrella's name* — `helm list` doesn't show them as separate.
- One value change to one subchart bumps the umbrella's version.
- Cycles in dependencies are easy to introduce, hard to debug.

</v-clicks>

<v-click>

For microservice environments, prefer **one release per service** plus a separate orchestration layer (Flux `Kustomization`, see Part 5). We'll see that in Block 2.

</v-click>

---
layout: section
---

# Part 3
## Multi-environment strategies

≈ 25 minutes

---

# The problem

```
mychart/
├── values.yaml
├── values-dev.yaml      # diff vs default
├── values-staging.yaml  # diff vs default + dev
└── values-prod.yaml     # diff vs default + staging
```

```bash
helm upgrade --install web ./mychart -f values.yaml -f values-prod.yaml -n prod
```

<v-clicks>

- Works fine for 2–3 environments.
- Falls apart at 10. Duplication, drift, "which env has the right setting?".
- Secrets get mixed with non-secrets.

</v-clicks>

---

# Pattern 1 — Values per env

The simplest. Keep `values.yaml` as defaults; one `values-<env>.yaml` per env, holding only the *differences*.

```yaml
# values.yaml — defaults that work in dev
replicaCount: 1
image: { tag: latest }
ingress: { enabled: false }
```

```yaml
# values-prod.yaml — diff only
replicaCount: 3
image: { tag: v1.4.2 }
ingress: { enabled: true, host: app.example.com }
```

<v-click>

Pro: zero new tools. Con: easy to lose track of inheritance.

</v-click>

---

# Pattern 2 — Helmfile

A declarative wrapper around Helm:

```yaml
# helmfile.yaml
environments:
  dev:    { values: [envs/dev.yaml] }
  prod:   { values: [envs/prod.yaml] }

releases:
- name: web
  namespace: web
  chart: oci://ghcr.io/our/charts/webapp
  version: 0.1.0
  values:
    - common.yaml
    - "envs/{{ .Environment.Name }}.yaml"
```

```bash
helmfile -e prod apply
```

<v-clicks>

- One file describes "all releases for this env".
- Diff-aware (`helmfile diff`).
- Plays well in CI; nice for ops-managed clusters that aren't on GitOps yet.

</v-clicks>

---

# Pattern 3 — Kustomize on Helm

```yaml
# kustomization.yaml
helmCharts:
- name: webapp
  releaseName: web
  version: 0.1.0
  repo: oci://ghcr.io/our/charts
  valuesFile: values-prod.yaml
patches:
- target: { kind: Deployment, name: web }
  patch: |-
    - op: add
      path: /spec/template/metadata/annotations/rollout
      value: "force"
```

<v-click>

Good escape hatch when your chart's values aren't expressive enough for a one-off override.

</v-click>

---

# Pattern 4 — Flux HelmRelease per env

GitOps-native: one `HelmRelease` Kubernetes object per environment, all referencing the same chart.

```yaml
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata: { name: web, namespace: web-prod }
spec:
  interval: 5m
  chart:
    spec:
      chart: webapp
      version: "0.1.0"
      sourceRef: { kind: HelmRepository, name: charts, namespace: flux-system }
  values:
    replicaCount: 3
    ingress: { host: app.example.com }
```

<v-click>

The Lesson-4 hands-on uses exactly this.

</v-click>

---

# Comparison

| Pattern | When |
|---------|------|
| **Values per env** | Up to 3 envs, no GitOps, hands-on shop |
| **Helmfile** | Many envs, no GitOps controller yet, "ops still drives" |
| **Kustomize on Helm** | Need a one-off override your chart can't express |
| **Flux HelmRelease** | GitOps shop, many envs, drift detection required |

---
layout: center
class: text-center
---

# Break

10 minutes.

When we come back: where the secrets live.

---
layout: section
---

# Part 4
## Secrets

≈ 25 minutes · the elephant in the values file

---

# Why default Secrets don't fit GitOps

A `Secret` in Kubernetes is base64-encoded, not encrypted. Putting one in git is putting it on the internet.

<v-clicks>

- Helm doesn't help. `--set db.password=...` ends up in the release Secret in plaintext-equivalent encoding.
- GitOps requires the desired state to be in git. Plain Secrets in git = leak.
- You need *some* mechanism that lives in git but isn't readable by humans.

</v-clicks>

---

# Four real options

| Tool | How it works |
|------|--------------|
| **Sealed Secrets** | Encrypt with a cluster-side public key; a controller decrypts in-cluster. |
| **SOPS** + Flux/helm-secrets | Encrypt with age/PGP/KMS; decrypt at apply time. |
| **External Secrets Operator** | Fetch real secrets from Vault/AWS SM/etc.; sync to K8s. |
| **Vault sidecar injector** | Pod-level injection from HashiCorp Vault. |

We'll cover them in that order, briefly.

---

# Sealed Secrets

```bash
echo -n changeme | kubeseal --raw --name db --from-file=/dev/stdin
# → AgB...long base64 string...
```

Commit a `SealedSecret`:

```yaml
apiVersion: bitnami.com/v1alpha1
kind: SealedSecret
metadata:
  name: db
  namespace: demo
spec:
  encryptedData:
    POSTGRES_PASSWORD: AgB...
```

<v-clicks>

- Only the in-cluster controller can decrypt. Encrypted values are cluster-specific.
- Simple, no external deps.
- Re-encryption is painful when keys rotate.

</v-clicks>

---

# SOPS + Flux

Flux has **first-class SOPS support** — no separate plugin needed.

```bash
# encrypt a file with age
sops --age age1... -e -i secrets/prod-db.yaml
# commit the encrypted file
```

```yaml
# Kustomization tells Flux to decrypt before apply
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
spec:
  decryption:
    provider: sops
    secretRef: { name: sops-age }
```

<v-clicks>

- Works with age, PGP, AWS KMS, GCP KMS, Vault.
- The encrypted file is git-safe; the keys never are.
- This is the standard combo with Flux.

</v-clicks>

---

# External Secrets Operator (ESO)

```yaml
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata: { name: db, namespace: demo }
spec:
  refreshInterval: 1h
  secretStoreRef: { kind: ClusterSecretStore, name: vault-backend }
  target: { name: db }
  data:
  - secretKey: POSTGRES_PASSWORD
    remoteRef: { key: secret/prod/db, property: password }
```

<v-clicks>

- The secret *lives* in Vault / AWS Secrets Manager / GCP / Azure / 1Password.
- ESO syncs the value into a real K8s Secret.
- Rotate in Vault → ESO reflects it. No git change.
- The standard choice for new platforms.

</v-clicks>

---

# Vault sidecar injection

```yaml
# Pod annotation
vault.hashicorp.com/agent-inject: "true"
vault.hashicorp.com/role: "web"
vault.hashicorp.com/agent-inject-secret-db.env: "secret/prod/db"
```

<v-clicks>

- A Vault Agent sidecar joins your pod and renders the secret to a file.
- The secret is never a K8s object — only files inside the pod.
- Strongest isolation; most operational overhead.

</v-clicks>

---

# Choosing

<v-clicks>

- Small team, no cloud KMS: **Sealed Secrets**.
- Using Flux already: **SOPS + Flux's native decryption**.
- Building a platform, already have Vault or AWS SM: **External Secrets**.
- Strict compliance, no K8s Secrets allowed: **Vault sidecar**.

</v-clicks>

<v-click>

For today's hands-on we'll keep secrets out of scope — the chart from Lesson 3 has none. We'll wire SOPS in for completeness only.

</v-click>

---
layout: section
---

# Part 5
## GitOps with Flux

≈ 25 minutes

---

# Two delivery models

<div class="grid grid-cols-2 gap-6">

<div>

### Push (classic CI/CD)

```
CI → kubectl apply
   → helm upgrade
   → cloud API
```

CI has credentials to your cluster.

</div>

<div>

### Pull (GitOps)

```
Cluster ← agent ← git
```

The cluster has credentials to git, not the other way around.

</div>

</div>

<br>

<v-click>

GitOps moves the "deploy authority" from CI into the cluster. Audit, drift detection, and rollback all get clearer.

</v-click>

---

# What GitOps tools do

<v-clicks>

- Watch a git repo (or several), plus other sources (OCI, Helm repos, S3).
- Render the desired manifests — Helm, Kustomize, plain YAML.
- Apply, then *reconcile forever*: every X minutes, re-diff source against cluster.
- Surface drift (cluster has changed) and out-of-sync (source has changed).
- Provide CRDs, an API, RBAC. UI is optional.

</v-clicks>

---

# Flux: a controller toolkit

Flux is intentionally modular — a set of focused controllers, each one a CRD:

```mermaid
flowchart LR
  GIT[(git repo)] --> SC[Source Controller]
  HR[(Helm repo)] --> SC
  OCI[(OCI registry)] --> SC
  SC -->|GitRepository<br/>HelmChart<br/>OCIRepository| KC[Kustomize<br/>Controller]
  SC --> HC[Helm Controller]
  KC -->|apply| API[(kube-apiserver)]
  HC -->|helm upgrade| API
  NC[Notification<br/>Controller] -.alerts.-> SLACK[Slack/Webhook]
  IC[Image<br/>Controller] -.bumps.-> GIT
```

<v-clicks>

- Source-Controller fetches and caches artifacts.
- Helm-Controller installs/upgrades `HelmRelease` resources.
- Kustomize-Controller applies `Kustomization` resources.
- Notification & Image controllers are opt-in.

</v-clicks>

---

# The two CRDs you'll write daily

<div class="grid grid-cols-2 gap-6">

<div>

### `HelmRepository`

Where the chart comes from.

```yaml
apiVersion: source.toolkit.fluxcd.io/v1
kind: HelmRepository
metadata: { name: charts, namespace: flux-system }
spec:
  type: oci
  url: oci://ttl.sh/dario
  interval: 5m
```

</div>

<div>

### `HelmRelease`

What to install, where, with what values.

```yaml
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata: { name: web, namespace: web-dev }
spec:
  interval: 5m
  chart:
    spec:
      chart: webapp
      version: "0.1.0"
      sourceRef:
        kind: HelmRepository
        name: charts
        namespace: flux-system
  values:
    replicaCount: 1
```

</div>

</div>

---

# Flux vs Argo CD (one slide, balanced)

| | Flux | Argo CD |
|--|------|---------|
| **Core** | Multiple controllers, CRD-first | Single component, Application CRD |
| **UI** | Optional (Weave GitOps OSS, separate) | First-class web UI |
| **Multi-env** | Multiple HelmReleases or Kustomization with overlays | Application / ApplicationSet |
| **Notifications** | Notification Controller (CRD) | Built-in |
| **Image automation** | Image Controllers (CRD) | Argo Image Updater (separate project) |
| **Footprint** | Smaller, modular | Larger, monolithic |

<v-click>

Both work. We're using Flux because it integrates naturally with Helm's OCI workflow and stays close to "Kubernetes objects all the way down".

</v-click>

---

# How Flux runs Helm

Important detail: Flux's Helm Controller **actually runs Helm**, not just `helm template`.

<v-clicks>

- It creates a Helm release Secret in the target namespace — the same `sh.helm.release.v1.web.v1` we saw in Lesson 2.
- `helm list -n web-dev` shows what Flux installed.
- `helm history`, `helm rollback` all work — though manual rollback fights Flux's reconciliation.
- Chart hooks (`pre-install`, `pre-upgrade`, `test`) run as you'd expect.

</v-clicks>

<v-click>

This is the major behavioural difference from Argo CD, which only runs `helm template`. With Flux, your Helm muscle memory keeps working.

</v-click>

---

# Drift detection

When someone runs `kubectl edit deploy web` on the cluster:

<v-clicks>

- Helm Controller's next reconcile (every `interval:`) sees `cluster != desired`.
- It runs a `helm upgrade` to restore the desired state.
- The HelmRelease's `status.lastAppliedRevision` is unchanged.
- Events on the HelmRelease object surface what happened.

</v-clicks>

<v-click>

Drift correction is automatic and unconditional. No "self-heal toggle" — it's the default.

</v-click>

---

# Bootstrap

For a real cluster:

```bash
flux bootstrap github \
  --owner=prometherion \
  --repository=fleet-infra \
  --branch=main \
  --path=clusters/prod \
  --personal
```

<v-clicks>

- Installs the controllers.
- Writes the bootstrap manifests into your git repo.
- From then on, every change is `git push`. Even Flux's own configuration.

</v-clicks>

<v-click>

For the laptop lab, we'll skip bootstrap and use the simpler `flux install`.

</v-click>

---

# Notifications

```yaml
apiVersion: notification.toolkit.fluxcd.io/v1beta3
kind: Alert
metadata: { name: slack }
spec:
  providerRef: { name: slack }
  eventSeverity: info
  eventSources:
  - kind: HelmRelease
    name: '*'
```

<v-click>

Wire releases to Slack, Teams, Discord, generic webhooks. Useful from day one — you want to know when a reconciliation fails.

</v-click>

---
layout: section
---

# Part 6
## CI/CD for charts

≈ 20 minutes

---

# The chart pipeline

```
git push → CI
  ├── helm lint
  ├── helm template
  ├── helm-docs            # regen README from values.yaml
  ├── ct lint              # chart-testing
  ├── ct install           # install into an ephemeral kind cluster
  ├── helm package
  ├── cosign sign
  └── helm push oci://…
```

<v-clicks>

- `chart-testing` (`ct`) is the de facto CI tool. It diffs versions, lints, and installs into ephemeral clusters.
- `helm-docs` keeps the README in sync with `values.yaml`.
- `cosign` signs the OCI artifact; `--verify` on install enforces it.

</v-clicks>

---

# chart-releaser

For publishing charts from a GitHub repo:

```yaml
# .github/workflows/release.yml
- uses: helm/chart-releaser-action@v1
  with:
    charts_dir: charts
```

<v-clicks>

- Detects which charts changed in a push to `main`.
- Packages each, attaches as a GitHub Release asset.
- Generates an `index.yaml` (or pushes OCI), enabling `helm repo add` against your repo.

</v-clicks>

---

# Image automation, the Flux way

Flux's image controllers can bump image tags in git automatically:

```yaml
apiVersion: image.toolkit.fluxcd.io/v1beta2
kind: ImageRepository
metadata: { name: webapp }
spec:
  image: ghcr.io/prometherion/webapp
  interval: 5m
---
apiVersion: image.toolkit.fluxcd.io/v1beta2
kind: ImagePolicy
spec:
  imageRepositoryRef: { name: webapp }
  policy:
    semver: { range: 1.x.x }
```

<v-click>

A new tag matching `1.x.x` lands in the registry → Flux opens a commit on git changing the values file → HelmRelease reconciles → rollout. No human in the loop.

</v-click>

---

# Renovate / Dependabot for chart deps

```json
{ "extends": ["config:base"], "kubernetes": {}, "helm-values": {} }
```

<v-clicks>

- Watches `Chart.yaml` dependency versions and `values.yaml` image tags.
- Opens PRs when upstream chart or image versions change.
- Routine bumps become PR review, not manual chasing.

</v-clicks>

---
layout: section
---

# Part 7
## Where Helm stops

≈ 10 minutes

---

# Helm is a templating engine

It is *not* a controller. Concretely:

<v-clicks>

- No ongoing reconciliation. Helm runs only when you (or Flux) invoke it.
- No domain awareness. It doesn't know your app needs leader election, a backup, a TLS renewal.
- No drift correction. (Flux does that *over* Helm.)
- No conditional behaviour based on cluster state.

</v-clicks>

---

# When you've outgrown charts

You'll feel it as: "I keep writing the same set of Kubernetes objects, plus a script that does *X* when the user changes *Y*."

<v-clicks>

- Postgres on K8s: a chart sets up the StatefulSet. An *operator* runs `pg_basebackup` for replicas, rotates passwords, fails over.
- cert-manager: not a chart that creates a Certificate — a controller that *watches* `Certificate` objects and produces real secrets from ACME.
- Capsule (Clastix): not a chart of Namespaces, but a controller that *behaves* when a Tenant resource appears.

</v-clicks>

<v-click>

You need code, not just templates. That's Lesson 5.

</v-click>

---
layout: center
class: text-center
---

# Break

10 minutes.

Then: Flux + the Lesson 3 chart, two environments.

---
layout: section
---

# Part 8
## Hands-on

≈ 55 minutes · GitOps with Flux

---

# What we'll build

```mermaid
flowchart LR
  OCI[(OCI registry<br/>ttl.sh)] -->|HelmRepository| SC[Source<br/>Controller]
  SC -->|HelmChart| HC[Helm<br/>Controller]
  HRDEV[HelmRelease<br/>web-dev] --> HC
  HRPROD[HelmRelease<br/>web-prod] --> HC
  HC -->|helm upgrade| K[kind cluster]
```

<v-clicks>

- Flux installed on the `kind` cluster.
- One `HelmRepository` pointing at the OCI registry where we pushed the Lesson 3 chart.
- Two `HelmRelease` objects: `web-dev` and `web-prod`, same chart, different values.
- Drift correction demonstrated by manually editing the cluster.

</v-clicks>

---

# Prereqs

```bash
kind get clusters                    # demo
kubectl config use-context kind-demo
helm version                         # 3.x
flux --version                       # install if missing
```

Install the `flux` CLI if you don't have it:

```bash
# macOS
brew install fluxcd/tap/flux

# Linux / any
curl -fsSL https://fluxcd.io/install.sh | sudo bash
```

You also need the Lesson 3 chart published. If you didn't push it, use `ttl.sh`:

```bash
cd ../lesson-03-authoring-helm-charts
helm package demo/webapp
helm push webapp-0.1.0.tgz oci://ttl.sh/$USER
```

---

# Step 1 — install Flux

For the lab we use the simpler `flux install` (no git bootstrap):

```bash
flux check --pre        # verify prerequisites
flux install            # install the controllers in flux-system namespace
flux check              # verify install
```

<v-clicks>

- Installs four controllers by default: source, kustomize, helm, notification.
- Creates the `flux-system` namespace.
- No git connection yet — we'll point at the OCI registry directly.

</v-clicks>

---

# Step 2 — declare a HelmRepository

```bash
# replace <handle> with whatever you pushed to
sed "s/CHANGEME/$USER/" demo/helmrepository.yaml | kubectl apply -f -

flux get sources helm
```

```yaml
# demo/helmrepository.yaml
apiVersion: source.toolkit.fluxcd.io/v1
kind: HelmRepository
metadata: { name: charts, namespace: flux-system }
spec:
  type: oci
  url: oci://ttl.sh/CHANGEME
  interval: 5m
```

---

# Step 3 — two HelmReleases

```bash
kubectl create ns web-dev
kubectl create ns web-prod
kubectl apply -f demo/helmrelease-dev.yaml
kubectl apply -f demo/helmrelease-prod.yaml

flux get helmreleases -A
helm list -A   # the cluster's Helm releases — yes, they're there
```

<v-click>

Wait a minute, then check pods:

```bash
kubectl -n web-dev  get pods    # 1 replica
kubectl -n web-prod get pods    # 3 replicas
```

</v-click>

---

# Step 4 — drift correction

Edit the cluster directly:

```bash
kubectl -n web-prod scale deploy web --replicas=1
kubectl -n web-prod get deploy web -w
```

<v-clicks>

- For the next `interval:` Flux notices `actual=1, desired=3`.
- The Helm Controller runs `helm upgrade`, the Deployment is scaled back to 3.
- Try the same with an image tag: `kubectl -n web-prod set image deploy/web webapp=nginx:1.20`. Same result.

</v-clicks>

---

# Step 5 — upgrade by changing the source

In a real setup, you'd push a new chart version (`0.1.1`) and update `HelmRelease.spec.chart.spec.version`.

For the lab:

```bash
# bump version in the Lesson 3 chart
helm package ../lesson-03-authoring-helm-charts/demo/webapp --version 0.1.1
helm push webapp-0.1.1.tgz oci://ttl.sh/$USER

# update both HelmReleases
sed -i 's/"0.1.0"/"0.1.1"/' demo/helmrelease-*.yaml
kubectl apply -f demo/helmrelease-dev.yaml -f demo/helmrelease-prod.yaml

flux get helmreleases -A
```

---

# Step 6 — observe with the CLI

```bash
flux events --for HelmRelease/web -n web-prod
flux logs --kind=HelmRelease --name=web -n web-prod
kubectl -n web-prod get secret -l owner=helm   # the release Secret is here
kubectl -n web-prod describe helmrelease web
```

<v-clicks>

- Flux records every reconciliation as Kubernetes Events on the HelmRelease.
- Because Flux runs `helm upgrade` proper, all the Helm primitives from Lesson 2 still work.
- Combine `kubectl describe` + `flux events` for debugging.

</v-clicks>

---

# Things to notice

<v-clicks>

- `helm list -A` **shows** both releases — Flux runs the real Helm, unlike Argo CD.
- Drift correction is automatic; there's no toggle.
- Adding `staging` is one more `HelmRelease` YAML.
- The same chart and the same release name in two namespaces work fine — that's the Helm 3 namespace-scoping from Lesson 2.

</v-clicks>

---
layout: section
---

# Wrap-up

---

# What you can do now

<v-clicks>

- Decide between values-per-env, Helmfile, Kustomize-on-Helm, and Flux HelmRelease.
- Pick a secrets strategy for the team you're in.
- Stand up Flux and deliver a chart through it.
- Recognise drift and understand how Flux corrects it.

</v-clicks>

---

# Where Helm stops, again

<v-clicks>

- The chart can't know your app needs *behaviour*: leader election, backups, certificate renewal.
- A controller — code that runs in the cluster, reacting to events — does.
- That's the Operator pattern.

</v-clicks>

<v-click>

Tomorrow we leave templates and start writing controllers.

</v-click>

---
layout: center
class: text-center
---

# Next: operators & CRDs

Lesson 5 — extending the Kubernetes API.
