---
theme: seriph
title: Devops e Automazione
info: Lesson 2 of 6 — Helm & Operators
class: text-center
highlighter: shiki
transition: slide-left
mdc: true
---

# Lesson 2
## Helm Fundamentals

4 hours · package management for Kubernetes

---

# Where we left off

End of Lesson 1, you had a 2-tier app on a `kind` cluster:

<v-clicks>

- 5 YAML files, ~150 lines.
- `app: web` repeated in 3 places. `namespace: demo` in 5.
- No notion of a "release" — just a pile of objects.
- Shipping the same thing to `staging` = copy-paste-edit.
- Rolling back means knowing exactly what you had before.

</v-clicks>

<v-click>

Today: the tool the Kubernetes ecosystem agreed on for this problem.

</v-click>

---

# Today

Four hours, three blocks:

<v-clicks>

- **Block 1 (≈85 min)** — What Helm is · the v2 → v3 story · install it · how it talks to your cluster · where it stores data.
- **Block 2 (≈75 min)** — Chart anatomy · repositories · the full CLI workflow · dependencies.
- **Block 3 (≈70 min)** — Hands-on: replace Lesson 1's hand-rolled YAML with real upstream charts. Wrap-up.

</v-clicks>

We're *consuming* charts today. Authoring them is Lesson 3.

---
layout: two-cols
---

# Agenda

::right::

1. What Helm is
2. Helm 2 vs Helm 3
3. Installing Helm
4. Helm + your cluster: kubeconfig & storage

*— break —*

5. Chart anatomy (overview)
6. Repositories
7. The Helm CLI workflow
8. Dependencies

*— break —*

9. **Hands-on:** the Lesson 1 app, packaged
10. Where Helm still hurts → Lessons 3 & 4

---
layout: section
---

# Part 1
## What Helm is

≈ 20 minutes

---

# The end of Lesson 1, recap

| Problem | What you'd want |
|---------|-----------------|
| Copy-paste YAML per environment | One template, many value files |
| Five files, one logical app | A single artefact: "the app" |
| No history of what was deployed | A revision number, a rollback verb |
| Want to share an app | An artefact you can publish to a registry |

<br>

These are the four jobs a **package manager** solves.

---

# A package manager, in 30 seconds

You've used one before:

<div class="grid grid-cols-2 gap-4 text-sm">

<div>

```bash
brew install postgresql
brew upgrade postgresql
brew uninstall postgresql
brew list
```

</div>

<div>

```bash
apt install postgresql
apt upgrade postgresql
apt remove postgresql
apt list --installed
```

</div>

</div>

<v-clicks>

- A **package** = files + metadata + version + dependencies.
- A **repository** = a place to get packages from.
- An **installation** = a deployed instance of a package.

</v-clicks>

<v-click>

Helm gives Kubernetes the same vocabulary — except instead of "binaries onto a host", we're shipping "manifests into a cluster".

</v-click>

---

# Helm in one line

> **A package manager for Kubernetes.**
> Charts are packages; releases are installations; revisions are versions.

<br>

<v-clicks>

- Helm is **a CLI on your laptop**. There is no server.
- It reads chart packages, renders templates with your values, and submits the result to the Kubernetes API.
- It remembers what it shipped so it can upgrade and roll back.

</v-clicks>

---

# Vocabulary

| Term | What it is |
|------|------------|
| **Chart** | A package — directory or `.tgz` containing templates + metadata |
| **Release** | An installation of a chart into a cluster — has a name + namespace |
| **Revision** | A version of a release — every `install` / `upgrade` / `rollback` makes one |
| **Repository** | A place to fetch charts (HTTP index or OCI registry) |
| **Values** | The inputs that customise a chart for a given release |

<br>

<v-click>

Same chart, installed twice → two **releases**.
Upgrade a release → new **revision** of that release.

</v-click>

---

# Three things to keep separate

```mermaid
flowchart LR
  C[Chart<br/>artifact] -->|render with values| M[Manifests]
  M -->|apply| K[(Kubernetes objects)]
  M -.->|snapshot| S[(Release Secret<br/>in the cluster)]
```

<v-clicks>

- The **chart** is an inert artefact. You can `helm pull` it and look at it on disk.
- The **rendered manifests** are what gets submitted to the API. No magic — they're plain Kubernetes YAML.
- The **release history** is metadata Helm keeps to know what's there and how to upgrade/rollback.

</v-clicks>

---
layout: section
---

# Part 2
## Helm 2 vs Helm 3

≈ 25 minutes · why the architecture changed

---

# The Helm 2 era

```mermaid
flowchart LR
  CLI[helm CLI] -->|gRPC| T[Tiller<br/>in cluster]
  T -->|cluster-admin| API[kube-apiserver]
```

<v-clicks>

- A **server-side component called Tiller** ran inside the cluster.
- It held release state and applied manifests on behalf of the client.
- It usually ran with cluster-admin privileges. Effectively: anyone who could talk to Tiller had cluster-admin.
- Securing it (TLS, namespaces) was painful and often skipped.

</v-clicks>

<v-click>

This was the single biggest reason people distrusted Helm in production.

</v-click>

---

# Helm 3: Tiller is gone

```mermaid
flowchart LR
  CLI[helm CLI] -->|HTTPS + your kubeconfig| API[kube-apiserver]
```

<v-clicks>

- **Helm 3 is a pure client.** There is nothing to install inside the cluster.
- It uses your kubeconfig — the same as `kubectl`.
- It acts as **you**. Your RBAC is what limits it.
- Release state moves into the cluster, stored as regular Kubernetes objects.

</v-clicks>

<v-click>

This is the change that made Helm acceptable to operations teams.

</v-click>

---

# v2 → v3, the big-picture diff

| Concern | Helm 2 | Helm 3 |
|---------|--------|--------|
| In-cluster component | Tiller | none |
| Credentials | Tiller's, often cluster-admin | yours (kubeconfig) |
| Release storage | ConfigMaps in `kube-system` | Secrets in the release's namespace |
| Release name uniqueness | cluster-wide | per namespace |
| CRDs in charts | mixed into templates | dedicated `crds/` directory |
| Value validation | none | `values.schema.json` |
| Chart deps file | `requirements.yaml` | merged into `Chart.yaml` |
| Registries | HTTP index | HTTP **+** OCI (first-class) |
| Library charts | not really | first-class (`type: library`) |
| `helm install <name>` | optional (auto-generated) | required (or `--generate-name`) |

---

# Storage: ConfigMaps → Secrets

In **Helm 2**:

```bash
$ kubectl -n kube-system get configmap -l OWNER=TILLER
NAME            DATA   AGE
myapp.v1        1      3d
myapp.v2        1      1d
```

In **Helm 3**:

```bash
$ kubectl -n demo get secret -l owner=helm
NAME                            TYPE                 DATA   AGE
sh.helm.release.v1.myapp.v1     helm.sh/release.v1   1      3d
sh.helm.release.v1.myapp.v2     helm.sh/release.v1   1      1d
```

<v-clicks>

- One object per **revision**, not per release.
- `kubectl delete secret sh.helm.release.v1.myapp.v2` rewrites your history. Don't do it manually.
- You can switch storage to ConfigMaps or PostgreSQL with `HELM_DRIVER`, but Secrets is the sane default.

</v-clicks>

---

# Scope: cluster-wide → namespaced

<div class="grid grid-cols-2 gap-6">

<div>

### Helm 2

```bash
helm install myapp ./chart   # in dev
helm install myapp ./chart   # in prod
# CONFLICT: "myapp" already in use
```

Names lived in one global table.

</div>

<div>

### Helm 3

```bash
helm install myapp ./chart -n dev   # OK
helm install myapp ./chart -n prod  # OK
```

Names are scoped to the target namespace.

</div>

</div>

<br>

<v-click>

A release is now identified by `(namespace, name)`. That's the unique key.

</v-click>

---

# CRDs got their own folder

<v-clicks>

- In v2: CRDs were templates like anything else, with `helm.sh/hook: crd-install`. Fragile.
- In v3: a chart can have a top-level `crds/` directory.
- CRDs in `crds/` are installed **once, before templates render**, and **never upgraded or deleted** by Helm.
- Why: CRDs are cluster-scoped, slow to validate, and dangerous to delete. Helm chose "install once, then leave alone".

</v-clicks>

<v-click>

Consequence: upgrading a chart **will not update its CRDs**. Operators usually ship a separate process for that.

</v-click>

---

# Other v3 changes worth knowing

<v-clicks>

- **`values.schema.json`** — JSON Schema validates a user's `values.yaml` before rendering. We'll use this in Lesson 3.
- **Three-way strategic merge** — `helm upgrade` now compares old manifest, new manifest, **and** live cluster state. Manual edits in the cluster are less likely to be silently overwritten.
- **OCI registries first-class** — push and pull charts from Docker Hub, GHCR, Harbor.
- **`helm test`** is a proper subcommand with a clear lifecycle.

</v-clicks>

---

# What this means today

<v-clicks>

- **You will never install Helm 2.** It went EOL in 2020.
- **You may still see old charts**: `requirements.yaml`, CRDs inside `templates/`, the `helm.sh/hook: crd-install` annotation. These are smells — modern charts don't do this.
- The remainder of the course is pure Helm 3.

</v-clicks>

---
layout: section
---

# Part 3
## Installing Helm

≈ 15 minutes

---

# What you need

<v-clicks>

- A working `kubectl` against a reachable cluster (we're keeping yesterday's `kind` cluster).
- An OS package manager **or** the official installer script.
- That's it. No server-side install.

</v-clicks>

---

# Install paths

<div class="grid grid-cols-2 gap-4">

<div>

### macOS

```bash
brew install helm
```

### Windows

```powershell
choco install kubernetes-helm
# or
scoop install helm
```

</div>

<div>

### Linux (Debian / Ubuntu)

```bash
curl -fsSL https://baltocdn.com/helm/signing.asc \
  | sudo gpg --dearmor -o /usr/share/keyrings/helm.gpg
echo "deb [signed-by=/usr/share/keyrings/helm.gpg] \
  https://baltocdn.com/helm/stable/debian/ all main" \
  | sudo tee /etc/apt/sources.list.d/helm-stable.list
sudo apt update && sudo apt install helm
```

### Linux (any)

```bash
curl -fsSL \
 https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 \
  | bash
```

</div>

</div>

---

# Verify

```bash
$ helm version
version.BuildInfo{Version:"v3.16.4", GitCommit:"...", GoVersion:"go1.22"}
```

<v-clicks>

- Helm has **one binary**. No daemon, no agent, no service.
- `helm version` prints only client info in v3 — there's no server to query.
- If you ever see `Server Version:` printed, you're on v2 in a museum.

</v-clicks>

---

# Shell completion

```bash
# bash
helm completion bash | sudo tee /etc/bash_completion.d/helm
# zsh
helm completion zsh > "${fpath[1]}/_helm"
# fish
helm completion fish | source
```

Saves a *lot* of typing — chart names, release names, flag names all autocomplete.

---

# Plugins

Helm has a plugin system. You'll meet two often:

<v-clicks>

- **`helm-diff`** — show the diff between a release's current state and what an upgrade would do. Essential for production sanity.
- **`helm-secrets`** — encrypt secret values with SOPS / age. We'll see it properly in Lesson 4.

</v-clicks>

```bash
helm plugin install https://github.com/databus23/helm-diff
helm plugin list
```

<v-click>

`helmfile`, despite the name, is a **separate tool** (not a plugin). Lesson 4.

</v-click>

---
layout: section
---

# Part 4
## Helm + your cluster

≈ 20 minutes · kubeconfig, RBAC, where data lives

---

# Helm uses your kubeconfig

```mermaid
flowchart LR
  KCFG[(~/.kube/config)] --> HELM[helm CLI]
  HELM -->|HTTPS + token / cert| API[kube-apiserver]
```

<v-clicks>

- Same discovery order as `kubectl`: `--kubeconfig` flag · `$KUBECONFIG` · `~/.kube/config`.
- Same context selection: whatever `kubectl config current-context` says.
- Same authentication: token, client cert, OIDC, exec plugin — Helm just inherits it.

</v-clicks>

---

# Confirm before you install

Before running any `helm install`, **always** check where it would land:

```bash
$ kubectl config current-context
kind-demo

$ kubectl config view --minify -o jsonpath='{.contexts[0].context.namespace}'
demo
```

<v-click>

The most common Helm accident in week one: installing into the wrong cluster because the context wasn't what you thought.

</v-click>

---

# Targeting a specific context or namespace

```bash
# pick a context explicitly
helm install web ./chart --kube-context staging-cluster

# pick a namespace
helm install web ./chart -n demo --create-namespace

# point at a non-default kubeconfig
KUBECONFIG=/tmp/admin.yaml helm install web ./chart
```

<v-clicks>

- `--namespace` (or `-n`) targets where the release will live.
- `--create-namespace` will create it if it doesn't exist. Otherwise the install fails.
- Releases without `-n` go to the kubeconfig's default namespace — usually `default`.

</v-clicks>

---

# Permissions: Helm runs as you

<v-clicks>

- There is no Helm service account. Helm makes API calls **with your kubeconfig credentials**.
- If you can't `kubectl create deployment`, you can't `helm install` a chart that creates one.
- For CI, give the pipeline its own ServiceAccount, bind it to a Role/ClusterRole, generate a kubeconfig from that. Helm is happy.

</v-clicks>

<v-click>

This is the practical security improvement over Tiller: the blast radius equals the operator's RBAC.

</v-click>

---

# Where release data is stored

Every release revision becomes **one Secret in the release's namespace**.

```bash
$ helm install web ./chart -n demo
$ kubectl -n demo get secret -l owner=helm
NAME                          TYPE                 DATA   AGE
sh.helm.release.v1.web.v1     helm.sh/release.v1   1      5s
```

<v-clicks>

- Name pattern: `sh.helm.release.v1.<release>.v<revision>`.
- Type: `helm.sh/release.v1`.
- The one `data` key holds gzip + base64 of the release manifest, values, and metadata.

</v-clicks>

---

# What's inside?

```bash
$ kubectl -n demo get secret sh.helm.release.v1.web.v1 \
    -o jsonpath='{.data.release}' \
  | base64 -d | base64 -d | gunzip | jq .
```

You get a JSON document with:

<v-clicks>

- `name`, `namespace`, `version`, `info.status` — release identity & state.
- `chart` — the chart metadata and the templates that produced this release.
- `config` — the values used.
- `manifest` — the rendered YAML that was applied.

</v-clicks>

<v-click>

Helm doesn't need a separate database. The cluster *is* the database.

</v-click>

---

# Practical consequences

<v-clicks>

- **Backups**: include namespace secrets, or you lose release history.
- **RBAC**: anyone who can read Secrets in a namespace can read every release ever installed there — including values that may contain *generated* secrets.
- **Debugging**: `helm get manifest`, `helm get values`, `helm history` all read these objects. You can read them with `kubectl` if Helm itself is broken.
- **Storage limit**: very large charts can hit Kubernetes' Secret size limit (~1 MiB). Rare, but happens with monorepo umbrellas.

</v-clicks>

---

# Changing the storage backend (rarely)

```bash
export HELM_DRIVER=secret      # default
export HELM_DRIVER=configmap   # legacy compatibility
export HELM_DRIVER=sql         # external PostgreSQL
export HELM_DRIVER=memory      # tests only — vanishes on exit
```

<v-click>

You almost never need this. Mentioned so you know what it is when a CI job sets it.

</v-click>

---
layout: center
class: text-center
---

# Break

10 minutes.

When we come back: a chart on disk, and using one.

---
layout: section
---

# Part 5
## Chart anatomy (overview)

≈ 15 minutes · we'll build one in Lesson 3

---

# What's in a chart

```
mychart/
├── Chart.yaml          # metadata — name, version, deps
├── values.yaml         # default inputs
├── values.schema.json  # optional — JSON schema for values
├── templates/          # go-templated K8s manifests
│   ├── deployment.yaml
│   ├── service.yaml
│   ├── _helpers.tpl    # named template partials
│   └── NOTES.txt       # printed after install
├── crds/               # CRDs installed once, never templated
├── charts/             # subcharts vendored here
└── README.md
```

<v-click>

That's it. A chart is a directory or `.tgz` of a directory.

</v-click>

---

# Chart.yaml

```yaml
apiVersion: v2                 # v2 = Helm 3 chart; v1 = Helm 2
name: webapp
version: 1.4.2                 # the CHART version (semver)
appVersion: "2.7.0"            # the APP version (informational)
description: A small web app
type: application              # or "library"
maintainers:
- name: dario
  email: dario@clastix.io
dependencies:
- name: postgresql
  version: "16.x"
  repository: oci://registry-1.docker.io/bitnamicharts
```

<v-clicks>

- `version` bumps every change to the chart.
- `appVersion` is just a label — does **not** change the image tag automatically.
- `apiVersion: v2` is the modern format. `v1` is a Helm-2 chart.

</v-clicks>

---

# values.yaml is the public API

```yaml
replicaCount: 3

image:
  repository: nginx
  tag: "1.27"
  pullPolicy: IfNotPresent

service:
  type: ClusterIP
  port: 80

ingress:
  enabled: false
  host: app.local
```

<v-clicks>

- Treat `values.yaml` like a function signature. Rename a key → users break.
- Provide sane defaults so a bare `helm install` works.
- Document each value in comments — `helm show values` prints this file verbatim.

</v-clicks>

---

# templates/ — the implementation

```yaml
# templates/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "webapp.fullname" . }}
spec:
  replicas: {{ .Values.replicaCount }}
  template:
    spec:
      containers:
      - name: app
        image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
```

<v-clicks>

- Go's `text/template` + Sprig functions.
- Values are accessed via `.Values`, release info via `.Release`, chart info via `.Chart`.
- We'll spend most of Lesson 3 here.

</v-clicks>

---

# NOTES.txt — what your user sees

```text
{{- if .Values.ingress.enabled }}
Your app is at: http://{{ .Values.ingress.host }}
{{- else }}
To reach the app:
  kubectl -n {{ .Release.Namespace }} port-forward \
    svc/{{ .Release.Name }} 8080:80
{{- end }}
```

<v-click>

Printed by `helm install` and `helm status`. Use it to tell users how to reach what you just installed.

</v-click>

---
layout: section
---

# Part 6
## Repositories

≈ 15 minutes

---

# Two repository worlds

<div class="grid grid-cols-2 gap-6">

<div>

### Traditional (HTTP)

A web server with an `index.yaml` listing chart `.tgz` files.

```bash
helm repo add bitnami \
  https://charts.bitnami.com/bitnami
helm repo update
helm search repo postgresql
```

</div>

<div>

### OCI registries

Charts as artifacts in a Docker registry. No `index.yaml` — the registry is the index.

```bash
helm install pg \
  oci://registry-1.docker.io/bitnamicharts/postgresql \
  --version 16.2.1
```

</div>

</div>

<v-click>

OCI is the direction the ecosystem is moving. Many big publishers have migrated. Some still ship both.

</v-click>

---

# `helm repo` commands

```bash
helm repo add bitnami       https://charts.bitnami.com/bitnami
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo update                  # refresh all repos' index.yaml
helm repo list
helm repo remove bitnami
```

<v-click>

`helm repo update` is the `apt update` of Helm. Forget it, and you'll install old chart versions.

</v-click>

---

# Finding a chart

<v-clicks>

- **`helm search repo <term>`** — across repos you've added.
- **`helm search hub <term>`** — queries Artifact Hub over HTTP, no `repo add` needed.
- **Artifact Hub** in the browser — the de facto directory.

</v-clicks>

```bash
$ helm search repo postgresql --versions | head -5
NAME                CHART VERSION  APP VERSION  DESCRIPTION
bitnami/postgresql  16.2.1         17.2.0       PostgreSQL ...
bitnami/postgresql  16.1.0         17.0.0       PostgreSQL ...
```

---

# Pinning chart versions

Always pin in production:

```bash
helm install pg bitnami/postgresql \
  --version 16.2.1 \
  -n demo --create-namespace
```

<v-clicks>

- Without `--version`, you get the **latest** the repo knows about — moving target.
- Pin in your repo / values file. Bump intentionally.
- `helm pull bitnami/postgresql --version 16.2.1` gets you the `.tgz` for offline inspection.

</v-clicks>

---

# Inspecting a chart before installing

```bash
helm show chart bitnami/postgresql        # Chart.yaml
helm show values bitnami/postgresql       # default values.yaml (read this!)
helm show readme bitnami/postgresql       # README
helm show all bitnami/postgresql          # everything
helm pull bitnami/postgresql --untar      # extract locally to read templates
```

<v-click>

Habit: **before** `helm install` of anything you don't know, do `helm show values` and skim. Charts that take 200 values aren't the same shape as charts that take 5.

</v-click>

---
layout: section
---

# Part 7
## The Helm CLI workflow

≈ 30 minutes · the verbs you'll use every day

---

# `helm install`

```bash
helm install <name> <chart> [-n <ns>] [-f values.yaml] [--set k=v] [--version X]
```

<v-clicks>

- `<name>` — what this release will be called in this namespace. Required.
- `<chart>` — a repo path (`bitnami/postgresql`), an OCI ref (`oci://…`), a local directory, or a `.tgz`.
- Helm renders templates, then submits objects to the API server, then writes the release Secret.

</v-clicks>

<v-click>

```text
$ helm install web bitnami/nginx -n demo --create-namespace
NAME: web
LAST DEPLOYED: Tue Apr 23 12:01:14 2026
NAMESPACE: demo
STATUS: deployed
REVISION: 1
NOTES:
  ...
```

</v-click>

---

# Generated names

```bash
helm install bitnami/nginx --generate-name
# NAME: nginx-1714060884
```

<v-click>

Helm picks a name. Useful for ad-hoc, terrible for production — you'll lose track. Always name your releases.

</v-click>

---

# `list` and `status`

```text
$ helm list -A
NAME  NAMESPACE  REVISION  STATUS    CHART          APP VERSION
web   demo       1         deployed  nginx-18.2.1   1.27.3

$ helm status web -n demo
... full NOTES.txt + the deployed/failed status …

$ helm get manifest web -n demo    # the YAML that was applied
$ helm get values   web -n demo    # the values used
$ helm get notes    web -n demo
```

<v-clicks>

- `list -A` = all namespaces (like `kubectl get -A`).
- `helm get *` are how you debug "what was actually deployed?"

</v-clicks>

---

# Values overrides

Two flags, multiple sources, **last wins**:

```bash
helm install web ./chart \
  -f values.yaml \                # file
  -f values-prod.yaml \           # second file, overrides first
  --set replicaCount=5 \          # one key
  --set-string image.tag=v1.4     # force string (no type coercion)
```

<v-click>

Resolution order, low → high precedence:

1. Chart's built-in `values.yaml`
2. Each `-f` file in the order given
3. `--set` / `--set-string` / `--set-file`

Always check what wins with `--dry-run`.

</v-click>

---

# Preview without installing

```bash
helm install web ./chart --dry-run --debug    # render + show what would be applied
helm template web ./chart                     # render only, no API server touched
helm template web ./chart | kubectl diff -f - # diff against the cluster
```

<v-clicks>

- `--dry-run` still talks to the API server (for things like server-side validation).
- `helm template` is pure local rendering — perfect for CI lint stages.
- `helm-diff` (plugin) is `kubectl diff` aware of Helm's revision history.

</v-clicks>

---

# `helm upgrade`

```bash
helm upgrade web ./chart -n demo -f values-prod.yaml
```

<v-clicks>

- New revision (v2, v3, …) per upgrade.
- Three-way merge: previous manifest, new manifest, live cluster state.
- Status moves through `pending-upgrade` → `deployed` (or `failed`).
- If `--atomic`, a failed upgrade auto-rolls back.

</v-clicks>

<v-click>

```bash
helm upgrade web ./chart \
  -n demo \
  --atomic \
  --timeout 5m \
  -f values-prod.yaml
```

</v-click>

---

# `--install`: idempotent upgrade

```bash
helm upgrade --install web ./chart -n demo -f values-prod.yaml
```

<v-clicks>

- Behaves as `install` if the release doesn't exist yet.
- Behaves as `upgrade` otherwise.
- **The CI/CD default.** Use it in every pipeline.

</v-clicks>

---

# `history` and `rollback`

```text
$ helm history web -n demo
REVISION  STATUS      CHART          DESCRIPTION
1         superseded  webapp-1.4.0   Install complete
2         deployed    webapp-1.4.2   Upgrade complete

$ helm rollback web 1 -n demo
Rollback was a success!

$ helm history web -n demo
REVISION  STATUS      CHART          DESCRIPTION
1         superseded  webapp-1.4.0   Install complete
2         superseded  webapp-1.4.2   Upgrade complete
3         deployed    webapp-1.4.0   Rollback to 1
```

<v-click>

A rollback is a **new revision**, not a state reset. Your history grows forward, always.

</v-click>

---

# `uninstall`

```bash
helm uninstall web -n demo
```

<v-clicks>

- Deletes the rendered objects.
- Deletes the release secrets.
- **Does not delete** CRDs from `crds/`. They're cluster-scoped state.
- **Does not delete** PVCs from StatefulSets by default — Kubernetes itself decides that.
- `--keep-history` preserves the release Secrets (useful for forensic).

</v-clicks>

---
layout: section
---

# Part 8
## Dependencies

≈ 10 minutes · just enough to understand subcharts

---

# Declaring dependencies

```yaml
# Chart.yaml
apiVersion: v2
name: myapp
version: 1.0.0
dependencies:
- name: postgresql
  version: "16.2.x"
  repository: https://charts.bitnami.com/bitnami
  alias: db
  condition: db.enabled
```

<v-clicks>

- Pin like any other chart.
- `alias` lets you rename or include the same dep twice.
- `condition` makes the dep optional — toggle via values.

</v-clicks>

---

# Fetching dependencies

```bash
helm dependency update     # resolve + download into charts/
helm dependency build      # use lock file, no network
helm dependency list
```

<v-clicks>

- Produces `Chart.lock` — commit it.
- Vendors `.tgz` files into `charts/`. **Don't** commit those.
- Without this step, install fails with "missing dependency".

</v-clicks>

---

# Passing values to subcharts

```yaml
# values.yaml of the parent
replicaCount: 3

db:                  # alias of the postgresql dep
  enabled: true
  auth:
    username: app
    database: appdb
```

<v-clicks>

- A top-level key matching the dep name (or alias) is its values block.
- Global values: under `global:` — visible to every subchart.
- Conventions matter: tighter coupling = more pain later.

</v-clicks>

---

# When to use a subchart

<v-clicks>

- Your app needs Postgres, you want it bundled, the cluster has no managed DB.
- A community chart already exists — don't write your own.
- For platform-level "install this whole stack" (umbrella charts), Lesson 4.

</v-clicks>

<v-click>

When **not** to:

- The dependency is a separate concern that other apps will share — install it once, separately.
- The dependency has its own lifecycle (a database, a message broker).

</v-click>

---
layout: center
class: text-center
---

# Break

10 minutes.

Then: replace yesterday's hand-rolled YAML with charts.

---
layout: section
---

# Part 9
## Hands-on

≈ 55 minutes · same app, packaged

---

# Goal

Take the Lesson 1 demo cluster and rebuild the 2-tier app **without writing any templates ourselves** — only by consuming upstream charts.

<v-clicks>

- Postgres → Bitnami chart.
- Ingress controller → `ingress-nginx` chart (replacing yesterday's raw apply).
- Web frontend → we'll still apply our hand-rolled `30-web.yaml` (we'll Helmify it in Lesson 3).

</v-clicks>

<v-click>

By the end you'll know which steps disappeared, and which got harder.

</v-click>

---

# Prereqs

Yesterday's `kind` cluster, plus Helm:

```bash
kind get clusters         # should list 'demo'
kubectl config use-context kind-demo
helm version              # any 3.x
```

<v-click>

If you trashed the cluster, recreate it:

```bash
kind create cluster \
  --config ../lesson-01-kubernetes-crash-course/demo/kind.yaml
```

</v-click>

---

# The lab, in steps

<v-clicks>

1. Add repos.
2. Install **ingress-nginx** via Helm.
3. Install **postgresql** via the Bitnami chart, with our own values.
4. Inspect the release Secret in the cluster.
5. Upgrade the postgres release with new values.
6. Roll back.
7. Install a *second* postgres release in a different namespace — same name, no conflict.
8. Uninstall and observe what's left.

</v-clicks>

---

# Step-by-step (1/2)

```bash
# 1 — repos
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo add bitnami       https://charts.bitnami.com/bitnami
helm repo update

# 2 — ingress controller (replaces yesterday's raw kubectl apply)
helm install ingress-nginx ingress-nginx/ingress-nginx \
  -n ingress-nginx --create-namespace \
  -f demo/ingress-nginx-values.yaml \
  --wait

# 3 — postgres
helm install pg bitnami/postgresql \
  -n demo --create-namespace \
  -f demo/postgres-values.yaml \
  --version 16.2.1
```

---

# Step-by-step (2/2)

```bash
# 4 — inspect what Helm wrote
helm list -A
kubectl -n demo get secret -l owner=helm
helm get values   pg -n demo
helm get manifest pg -n demo | head -40

# 5 — upgrade (bump persistence size in demo/postgres-values.yaml, then)
helm upgrade pg bitnami/postgresql \
  -n demo \
  -f demo/postgres-values.yaml \
  --version 16.2.1

# 6 — rollback
helm history  pg -n demo
helm rollback pg 1 -n demo

# 7 — second release, different namespace, same name
kubectl create ns other
helm install pg bitnami/postgresql -n other -f demo/postgres-values.yaml

# 8 — uninstall
helm uninstall pg -n other
kubectl -n other get pvc   # note what survives
```

---

# What disappeared, what didn't

<v-clicks>

- ✓ No StatefulSet YAML to hand-write.
- ✓ Rollback is one command.
- ✓ "Same chart, two environments" is two `helm install` calls.

</v-clicks>

<v-click>

But:

- The chart's default `values.yaml` is 1000+ lines.
- You need to know which knob to turn.
- Secret values in `values.yaml` end up in cluster Secrets in plaintext-equivalent encoding.
- No multi-environment story yet (we just `-f`'d a file).
- The chart is someone else's — *you* didn't write `web`.

</v-click>

---
layout: section
---

# Wrap-up

---

# What you can do now

<v-clicks>

- Install Helm and confirm it's a client-only tool.
- Reason about *why* Tiller is gone and where release state lives.
- Add repos, pin versions, install a chart, see what was applied.
- Use `install --atomic`, `upgrade --install`, `rollback`, `history`.
- Read a release Secret directly with `kubectl` if Helm misbehaves.

</v-clicks>

---

# Where Helm still hurts

The lab worked. Real life has more questions:

<v-clicks>

- Three environments, same chart — how, without copy-pasted values files?
- Where do secret values **really** live? (Hint: not in git.)
- The chart maintainer ships a breaking change — how do you stage that?
- You want **your** chart for **your** app — how does that even start?

</v-clicks>

<v-click>

Lesson 3 — you become the chart author.
Lesson 4 — you become the chart deliverer.

</v-click>

---
layout: center
class: text-center
---

# Next: authoring charts

Lesson 3 — Go templates, Sprig, partials, hooks, schema, OCI distribution.

You'll write your first chart from `helm create`, and the Lesson 1 app will be the test subject.
