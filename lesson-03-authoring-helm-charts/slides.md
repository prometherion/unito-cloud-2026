---
theme: seriph
title: Devops e Automazione
info: Lesson 3 of 6 — Helm & Operators
class: text-center
highlighter: shiki
transition: slide-left
mdc: true
---

# Lesson 3
## Authoring Helm Charts

4 hours · from `helm create` to a chart on a registry

---

# Where we left off

End of Lesson 2 you could *use* charts. You also saw the limits:

<v-clicks>

- Bitnami's `values.yaml` is 1000+ lines. Yours doesn't have to be.
- The Lesson 1 `web` Deployment is still hand-rolled YAML. It needs to become a chart.
- Secret values still go into release Secrets in plain encoding.
- Multi-environment is "another `-f` file" — fine for two, terrible for ten.

</v-clicks>

<v-click>

Today: become the author. Lesson 4 will fix the delivery story.

</v-click>

---

# Today

Four hours, three blocks:

<v-clicks>

- **Block 1 (≈85 min)** — `helm create` · the Go template language · built-in objects · partials.
- **Block 2 (≈75 min)** — Schema validation · hooks · tests · packaging to OCI.
- **Block 3 (≈70 min)** — Hands-on: Helmify the Lesson 1 web app end-to-end, publish it.

</v-clicks>

By the end of today, the `30-web.yaml` from Lesson 1 will no longer exist — it'll be a chart you ship.

---
layout: two-cols
---

# Agenda

::right::

1. Chart anatomy, hands-on
2. The Go template language
3. Built-in objects
4. Named templates & partials

*— break —*

5. Values schema
6. Lifecycle hooks
7. Tests
8. OCI distribution

*— break —*

9. **Hands-on:** Helmify the Lesson 1 app
10. Wrap-up

---
layout: section
---

# Part 1
## Chart anatomy, hands-on

≈ 15 minutes

---

# `helm create`

The fastest way into a chart is to let Helm scaffold one:

```bash
$ helm create webapp
Creating webapp

$ tree webapp
webapp
├── Chart.yaml
├── charts/
├── templates/
│   ├── NOTES.txt
│   ├── _helpers.tpl
│   ├── deployment.yaml
│   ├── hpa.yaml
│   ├── ingress.yaml
│   ├── service.yaml
│   ├── serviceaccount.yaml
│   └── tests/
│       └── test-connection.yaml
└── values.yaml
```

<v-click>

An opinionated starter: Deployment + Service + (optional) Ingress + (optional) HPA + ServiceAccount + a smoke test.

</v-click>

---

# `Chart.yaml`, the minimum

```yaml
apiVersion: v2          # always v2 for Helm 3
name: webapp            # the chart's name, used in default fullname
version: 0.1.0          # chart version — bump on every change
appVersion: "1.0.0"     # informational — your app's version
description: A web app for the course
type: application       # or 'library'
```

<v-clicks>

- `version` is **semver** and identifies the chart artifact.
- `appVersion` is a label only — it does *not* set image tags.
- A library chart has `type: library` and ships no rendered output of its own.

</v-clicks>

---

# What a minimum chart looks like

The smallest viable chart is:

```
mychart/
├── Chart.yaml
└── templates/
    └── configmap.yaml
```

```yaml
# templates/configmap.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: hello
data:
  message: world
```

```bash
helm install h ./mychart
```

<v-click>

That's it. Helm is "structured text rendering + lifecycle". You can grow from this one file.

</v-click>

---

# Read what `helm create` gave you

Before we touch the language, open the generated `templates/deployment.yaml`.

<v-clicks>

- It references `.Values.replicaCount`, `.Values.image.repository`.
- It uses `include "webapp.fullname"` — a named template.
- It has whitespace markers `{{-` and `-}}`.
- It uses `toYaml`, `nindent`, `quote`.

</v-clicks>

<v-click>

The rest of Part 2 explains every one of those.

</v-click>

---
layout: section
---

# Part 2
## The Go template language

≈ 30 minutes · the meat of authoring

---

# Why Go templates

<v-clicks>

- Helm is written in Go. Go's `text/template` is the obvious choice.
- Whitespace-aware, type-aware, safe (no `eval`).
- Helm adds the **Sprig** function library on top — strings, math, lists, dicts, dates, crypto.

</v-clicks>

<v-click>

If you've used Jinja, ERB, or Handlebars: same idea, slightly stricter syntax.

</v-click>

---

# Actions

Anything between `{{` and `}}` is a **template action**:

```yaml
# template
name: {{ .Values.name }}-server

# rendered, with values.yaml: name: web
name: web-server
```

<v-clicks>

- Inside actions, the language is Go's template syntax.
- Outside actions, the file is just text — Helm doesn't try to parse YAML until *after* rendering.
- A typo inside an action → render error. A typo outside → YAML error from `kubectl`.

</v-clicks>

---

# Comments

Two kinds:

```yaml
# This is a YAML comment — appears in rendered output

{{/* This is a template comment — NOT in rendered output */}}
```

<v-click>

Use template comments for "note to chart author"; YAML comments for "note to user reading the rendered manifest".

</v-click>

---

# Pipelines

The output of one expression feeds the next via `|`:

```yaml
name: {{ .Values.name | default "web" | upper | quote }}
# → name: "WEB"
```

<v-clicks>

- `default "web"` — fall back when the value is empty.
- `upper` — uppercase.
- `quote` — wrap in double quotes, safely escaped.

</v-clicks>

<v-click>

Read pipelines left-to-right: value → first filter → second filter → output.

</v-click>

---

# Whitespace control

YAML cares about indentation. Templates emit blank lines unless told otherwise.

```yaml
{{ if .Values.flag }}
foo: bar
{{ end }}
```

renders as:

```

foo: bar

```

— two extra blank lines.

```yaml
{{- if .Values.flag }}
foo: bar
{{- end }}
```

renders as:

```
foo: bar
```

<v-click>

`{{-` eats whitespace *before*; `-}}` eats whitespace *after*. Use them on every control-flow action.

</v-click>

---

# Functions you'll use every day

| Function | What it does |
|----------|-------------|
| `default X Y` | If Y is empty/zero, use X |
| `quote X` | `"X"`, escaped |
| `squote X` | `'X'`, escaped |
| `upper`, `lower`, `title` | string case |
| `trim`, `trimAll`, `trimPrefix`, `trimSuffix` | strip whitespace/chars |
| `indent N`, `nindent N` | indent N spaces (`nindent` adds a newline first) |
| `toYaml` | render a value as YAML |
| `b64enc`, `b64dec` | base64 |
| `sha256sum` | hash a string |
| `now`, `date "2006-01-02"` | dates (Go's reference date format) |
| `tpl` | render a string *as a template* |

<v-click>

Sprig has ~150 of these. Skim once: https://masterminds.github.io/sprig/.

</v-click>

---

# `toYaml` + `nindent`: the workhorse

When you want to embed a whole values block:

```yaml
# template
spec:
  resources:
    {{- toYaml .Values.resources | nindent 4 }}
```

```yaml
# values.yaml
resources:
  requests: { cpu: 50m, memory: 64Mi }
  limits:   { cpu: 200m, memory: 128Mi }
```

```yaml
# rendered
spec:
  resources:
    requests:
      cpu: 50m
      memory: 64Mi
    limits:
      cpu: 200m
      memory: 128Mi
```

<v-click>

`nindent 4` = newline, then indent by 4. Without that newline, the first line of the YAML block sticks to whatever's before it.

</v-click>

---

# Conditionals

```yaml
{{- if .Values.ingress.enabled }}
apiVersion: networking.k8s.io/v1
kind: Ingress
...
{{- end }}

{{- if eq .Values.service.type "LoadBalancer" }}
# only for LB
{{- else if .Values.service.nodePort }}
# only for NodePort
{{- else }}
# default
{{- end }}
```

<v-clicks>

- Falsey: empty string, `nil`, `0`, `false`, empty list/map.
- Operators: `eq`, `ne`, `lt`, `gt`, `le`, `ge`, `and`, `or`, `not`.
- These are **functions**, not infix operators: `{{ if and .a .b }}` not `.a && .b`.

</v-clicks>

---

# Ranges (loops)

```yaml
{{- range .Values.tolerations }}
- key: {{ .key | quote }}
  operator: {{ .operator | quote }}
  effect: {{ .effect | quote }}
{{- end }}
```

<v-clicks>

- Inside `range`, `.` rebinds to the current item.
- With index: `{{- range $i, $v := .Values.items }}`.
- Over a map: `{{- range $k, $v := .Values.labels }}`.

</v-clicks>

---

# `with`: scope shortcut

```yaml
{{- with .Values.image }}
image: "{{ .repository }}:{{ .tag }}"
imagePullPolicy: {{ .pullPolicy }}
{{- end }}
```

<v-clicks>

- Inside `with`, `.` rebinds to `.Values.image`.
- The block is skipped entirely if `.Values.image` is empty.
- Convenient for deeply nested values, dangerous because `.` no longer means root.

</v-clicks>

---

# Inside `range`/`with`, you lose `.`

To reach the chart root from inside:

```yaml
{{- range .Values.containers }}
- name: {{ .name }}
  image: {{ .image }}
  env:
  - name: RELEASE
    value: {{ $.Release.Name }}    # $ = original top-level scope
{{- end }}
```

<v-click>

`$` always points at the root context. Reach for it whenever you've lost track of where you are.

</v-click>

---

# Variables

```yaml
{{- $fullname := include "webapp.fullname" . }}
{{- $labels   := include "webapp.labels"   . }}

apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ $fullname }}
  labels:
    {{- $labels | nindent 4 }}
```

<v-click>

Useful for re-using a computed value many times in one file, without recomputing.

</v-click>

---

# Render and look

The fastest way to learn the language is to template and read.

```bash
helm template webapp ./webapp
helm template webapp ./webapp -s templates/deployment.yaml
helm template webapp ./webapp --debug
helm template webapp ./webapp --set image.tag=v2 -f my-values.yaml
```

<v-clicks>

- `-s` renders only one template — great for debugging one file.
- `--debug` keeps comments and dumps the values used.
- Use this constantly while authoring.

</v-clicks>

---
layout: section
---

# Part 3
## Built-in objects

≈ 15 minutes · what `.Release`, `.Chart`, `.Files` give you

---

# `.Values`

Already met. The merged result of:

1. The chart's `values.yaml`
2. Any `-f` file the user passed
3. `--set` overrides

```yaml
replicas: {{ .Values.replicaCount | default 1 }}
```

Treat the *shape* of `.Values` as your public API. Renaming a key breaks every user.

---

# `.Release`

What the user is doing right now:

```yaml
name:        {{ .Release.Name }}        # the release name (e.g. 'web')
namespace:   {{ .Release.Namespace }}   # 'demo'
revision:    {{ .Release.Revision }}    # 1, 2, 3, ...
isUpgrade:   {{ .Release.IsUpgrade }}   # bool
isInstall:   {{ .Release.IsInstall }}   # bool
```

<v-click>

`.Release.Name` is what makes the same chart produce *different* releases. Embed it in resource names, labels, and selectors.

</v-click>

---

# `.Chart`

The `Chart.yaml`, parsed:

```yaml
name:       {{ .Chart.Name }}        # 'webapp'
version:    {{ .Chart.Version }}     # '0.1.0'
appVersion: {{ .Chart.AppVersion }}  # '1.0.0'
```

<v-click>

Use these in labels (`app.kubernetes.io/version`, `helm.sh/chart`) so you can identify what produced a deployed object.

</v-click>

---

# `.Files`

Read non-template files from the chart directory:

```yaml
data:
  config.json: |
    {{- .Files.Get "config/config.json" | nindent 4 }}

  # All files under config/, as ConfigMap data:
  {{- (.Files.Glob "config/*.json").AsConfig | nindent 2 }}

  # Same idea, but base64-encoded for a Secret:
  {{- (.Files.Glob "secret/*").AsSecrets | nindent 2 }}
```

<v-click>

Useful for shipping non-template assets (a JSON schema, a TLS cert, an init script) without inlining them in the template.

</v-click>

---

# `.Capabilities`

What the *target cluster* supports:

```yaml
{{- if .Capabilities.APIVersions.Has "networking.k8s.io/v1/Ingress" }}
apiVersion: networking.k8s.io/v1
{{- else }}
apiVersion: networking.k8s.io/v1beta1
{{- end }}
```

<v-click>

The standard way to ship one chart that works on multiple Kubernetes versions.

</v-click>

---

# `.Template`

The current template being rendered:

```yaml
{{ .Template.Name }}      # 'webapp/templates/deployment.yaml'
{{ .Template.BasePath }}  # 'webapp/templates'
```

<v-click>

Useful mostly inside partials when you need to know who's calling you. Rarely needed.

</v-click>

---
layout: section
---

# Part 4
## Named templates & partials

≈ 20 minutes · the `_helpers.tpl` file

---

# The problem partials solve

You'll write the same labels, fullname, selector ten times.

```yaml
# everywhere:
metadata:
  name: web-deployment
  labels:
    app.kubernetes.io/name: web
    app.kubernetes.io/instance: {{ .Release.Name }}
    app.kubernetes.io/version: {{ .Chart.AppVersion }}
    helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
```

You want **one** definition, used from many places.

---

# `define` + `include`

In `templates/_helpers.tpl`:

```yaml
{{/*
Common labels.
*/}}
{{- define "webapp.labels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end }}
```

In any template:

```yaml
metadata:
  labels:
    {{- include "webapp.labels" . | nindent 4 }}
```

<v-clicks>

- `define` declares a partial.
- `include` calls it with a context (`.`), returning a string.
- The string can be piped — that's why we use `nindent`.

</v-clicks>

---

# Filenames starting with `_`

Files in `templates/` whose name starts with `_` are **not rendered as manifests**. They exist only to host `define` blocks.

```
templates/
├── _helpers.tpl     # nothing rendered — partials only
├── deployment.yaml  # rendered
└── service.yaml     # rendered
```

<v-click>

By convention, all partials live in `_helpers.tpl`. Big charts split into `_labels.tpl`, `_names.tpl`, etc.

</v-click>

---

# `include` vs `template`

Two ways to use a defined partial. Use `include`.

<div class="grid grid-cols-2 gap-4">

<div>

### `template` (built-in)

```yaml
{{ template "webapp.labels" . }}
```

Outputs directly into the document.
**Cannot be piped.**

</div>

<div>

### `include` (Helm-only)

```yaml
{{ include "webapp.labels" . | nindent 4 }}
```

Returns a string. Pipeable.

</div>

</div>

<br>

<v-click>

`include` is what you want 95% of the time, because you usually need to `nindent` the result.

</v-click>

---

# Read what `helm create` gave you

`_helpers.tpl` from `helm create` includes:

```yaml
{{- define "webapp.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}
```

<v-clicks>

- `trunc 63` — Kubernetes name limit.
- `trimSuffix "-"` — never end on a hyphen.
- `contains $name .Release.Name` — avoid stuttering names like `nginx-nginx`.

</v-clicks>

<v-click>

You almost never need to write this from scratch. Keep it.

</v-click>

---

# A useful set of partials

The shape you'll write in every chart:

```yaml
{{- define "<chart>.name"          -}}  # bare chart name, overridable
{{- define "<chart>.fullname"      -}}  # release-unique name
{{- define "<chart>.chart"         -}}  # "name-version" for helm.sh/chart
{{- define "<chart>.labels"        -}}  # full label set
{{- define "<chart>.selectorLabels" -}} # selector subset
```

<v-click>

**Selector labels** are the minimum set used by Service selectors. They **must not change** between revisions, or Services break. Common labels include things like `app.kubernetes.io/version` that change every release.

</v-click>

---
layout: center
class: text-center
---

# Break

10 minutes.

When we come back: schema, hooks, distribution.

---
layout: section
---

# Part 5
## Values schema

≈ 15 minutes

---

# Why a schema

Two failure modes that schemas fix:

<v-clicks>

- Typo: user wrote `replicaCount: "3"` (string) instead of `3` (int). Your template silently does the wrong math.
- Missing required: chart needs `image.repository`, user forgot. Install fails *during apply*, with a confusing K8s error, not a Helm one.

</v-clicks>

<v-click>

`values.schema.json` is JSON Schema validation that runs **before** rendering. Fails loud, fast, in the user's frame.

</v-click>

---

# A small schema

`webapp/values.schema.json`:

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "type": "object",
  "additionalProperties": false,
  "required": ["image"],
  "properties": {
    "replicaCount": { "type": "integer", "minimum": 1 },
    "image": {
      "type": "object",
      "required": ["repository", "tag"],
      "properties": {
        "repository": { "type": "string" },
        "tag":        { "type": "string" },
        "pullPolicy": { "enum": ["Always", "IfNotPresent", "Never"] }
      }
    }
  }
}
```

---

# It runs automatically

```bash
$ helm install web ./webapp --set replicaCount=zero
Error: values don't meet the specifications of the schema(s):
- replicaCount: Invalid type. Expected: integer, given: string
```

<v-clicks>

- Schema runs on every `install`, `upgrade`, `template`.
- Add it incrementally — start with `required`, then types, then enums.
- `additionalProperties: false` flags typos in keys. Recommended on top level.

</v-clicks>

---
layout: section
---

# Part 6
## Lifecycle hooks

≈ 20 minutes

---

# What hooks are for

Some operations don't fit inside the normal apply lifecycle:

<v-clicks>

- Run a database migration **before** the new pods start.
- Validate cluster prerequisites **before** install.
- Send a notification **after** every upgrade.
- Clean up external resources **before** uninstall.

</v-clicks>

<v-click>

Hooks let you attach K8s objects to a release with explicit *timing* relative to the lifecycle.

</v-click>

---

# The hook events

| Hook | When it runs |
|------|-------------|
| `pre-install` | Before any chart resource is rendered |
| `post-install` | After all resources are created |
| `pre-upgrade` | Before resources are updated |
| `post-upgrade` | After resources are updated |
| `pre-delete` | Before resources are deleted |
| `post-delete` | After deletion |
| `pre-rollback` | Before rollback applies |
| `post-rollback` | After rollback applies |
| `test` | When `helm test` runs |

---

# A migration hook

```yaml
apiVersion: batch/v1
kind: Job
metadata:
  name: {{ include "webapp.fullname" . }}-migrate
  annotations:
    "helm.sh/hook": pre-upgrade,pre-install
    "helm.sh/hook-weight": "-5"
    "helm.sh/hook-delete-policy": before-hook-creation,hook-succeeded
spec:
  template:
    spec:
      restartPolicy: Never
      containers:
      - name: migrate
        image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
        command: ["./migrate", "up"]
```

<v-clicks>

- The Job is created and waited for, **before** the upgrade applies new pods.
- If the Job fails, the upgrade fails — no broken rollout.

</v-clicks>

---

# Hook weights and ordering

```yaml
annotations:
  "helm.sh/hook-weight": "-5"
```

<v-clicks>

- Lower number = runs earlier.
- Sort is *stable* between hooks with the same weight.
- Negative weights are conventional for "must run very first".

</v-clicks>

<v-click>

Use weights to order a small set of hooks (migration → cache-warm → notify). Beyond ~3 hooks, you're probably building a workflow that doesn't belong in Helm.

</v-click>

---

# Hook delete policies

```yaml
annotations:
  "helm.sh/hook-delete-policy": before-hook-creation,hook-succeeded
```

<v-clicks>

- `before-hook-creation` (default) — delete the previous instance before creating this one.
- `hook-succeeded` — delete after success. Keeps the namespace clean.
- `hook-failed` — delete on failure. Set this when you want to inspect failed Jobs by hand.

</v-clicks>

---

# Hook resources are NOT release-tracked

Hook objects are managed entirely by Helm's hook lifecycle, not by the release manifest.

<v-clicks>

- They won't show up in `helm get manifest`.
- Helm decides when to delete them via the policy.
- They survive `helm uninstall` only if you set explicit policies.

</v-clicks>

---

# Hooks vs init containers vs Jobs

| Use | When |
|-----|------|
| **Init container** | Per-pod setup (wait for DB, fetch secret) |
| **Plain Job** in `templates/` | Long-running batch tied to the app |
| **Hook** | Tied to install/upgrade/rollback timing |

<v-click>

If you reach for hooks to do "stuff that runs every time", it might want to be an init container or a Job instead.

</v-click>

---
layout: section
---

# Part 7
## Tests

≈ 10 minutes

---

# `helm test`

A subset of hooks for verification:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: {{ include "webapp.fullname" . }}-test-connection
  annotations:
    "helm.sh/hook": test
    "helm.sh/hook-delete-policy": before-hook-creation,hook-succeeded
spec:
  restartPolicy: Never
  containers:
  - name: wget
    image: busybox
    command: ["wget", "{{ include "webapp.fullname" . }}:{{ .Values.service.port }}"]
```

```bash
$ helm test web -n demo
NAME: web
TEST SUITE: web-test-connection
STATUS: Pass
```

<v-click>

Run on demand, not on every install. Great for CI: `helm install --wait && helm test`.

</v-click>

---
layout: section
---

# Part 8
## Distribution

≈ 15 minutes

---

# `helm package`

Turn a chart directory into a `.tgz`:

```bash
$ helm package ./webapp
Successfully packaged chart and saved it to:
  /home/dario/.../webapp-0.1.0.tgz
```

<v-clicks>

- Filename is `<name>-<version>.tgz`.
- Bump `version:` in `Chart.yaml` before packaging. Helm won't overwrite an existing tarball.
- Sign with `--sign` to produce a `.prov` provenance file.

</v-clicks>

---

# Publishing to OCI

OCI registries are the modern way:

```bash
# log in once
helm registry login ghcr.io -u $GITHUB_USER -p $GITHUB_TOKEN

# push the packaged chart
helm push webapp-0.1.0.tgz oci://ghcr.io/dariotranchitella/charts

# consume from anywhere
helm install web \
  oci://ghcr.io/dariotranchitella/charts/webapp \
  --version 0.1.0
```

<v-clicks>

- Same registry that holds container images can hold charts.
- No `index.yaml`; the registry's manifest API is the source of truth.
- Works with Docker Hub, GHCR, Harbor, Quay, ECR, ACR, GCR.

</v-clicks>

---

# Provenance and signing

```bash
helm package ./webapp \
  --sign --key 'dario@clastix.io' \
  --keyring ~/.gnupg/secring.gpg
```

Produces `webapp-0.1.0.tgz` + `webapp-0.1.0.tgz.prov`.

<v-clicks>

- Or use `cosign` against the OCI artifact for keyless / SLSA signing.
- Verification: `helm install ... --verify`.

</v-clicks>

<v-click>

For internal charts, provenance is overkill. For charts you publish, sign them.

</v-click>

---

# Versioning charts

```yaml
# Chart.yaml
version: 0.2.3
appVersion: "1.4.0"
```

<v-clicks>

- Bump **chart version** for *any* change to the chart — templates, defaults, deps.
- Bump **app version** when the bundled app changes.
- Tag git commits to match. `helm-docs` and chart-releaser can automate.

</v-clicks>

---
layout: center
class: text-center
---

# Break

10 minutes.

Then: Helmify the Lesson 1 app.

---
layout: section
---

# Part 9
## Hands-on

≈ 55 minutes · same app, your chart

---

# Goal

Take the 5 YAML files from Lesson 1 and turn them into a chart.

<v-clicks>

- One Chart.yaml, one values.yaml, templates for each resource.
- A `values.schema.json` so typos are caught.
- A post-install test that hits the web service.
- Package, push to a registry, install from the registry.

</v-clicks>

---

# Reference chart in `demo/`

A full working chart is in `demo/webapp/` for comparison. Build yours from scratch first and look at the reference only when stuck.

```
demo/webapp/
├── Chart.yaml
├── values.yaml
├── values.schema.json
└── templates/
    ├── _helpers.tpl
    ├── configmap.yaml
    ├── deployment.yaml
    ├── service.yaml
    ├── ingress.yaml
    ├── NOTES.txt
    └── tests/
        └── test-connection.yaml
```

---

# Step-by-step

<v-clicks>

1. `helm create webapp` — get the scaffold.
2. Replace `templates/deployment.yaml` with a version that matches Lesson 1's `30-web.yaml` but uses values.
3. Add `templates/configmap.yaml` for the `WELCOME` message.
4. Adjust `templates/service.yaml` and `templates/ingress.yaml` to use your selectors.
5. Write `values.schema.json` requiring `image.repository` and `image.tag`.
6. Add a test in `templates/tests/`.
7. `helm lint ./webapp && helm template demo ./webapp`.
8. `helm install web ./webapp -n demo --create-namespace`.
9. `helm test web -n demo`.
10. `helm package ./webapp`.
11. `helm push webapp-0.1.0.tgz oci://ttl.sh/<your-handle>` *(ttl.sh is a free ephemeral registry)*.
12. `helm uninstall web -n demo` and reinstall from the registry.

</v-clicks>

---

# Things to notice

<v-clicks>

- `helm template` shows you the rendered YAML. Diff it against Lesson 1's hand-rolled files.
- Adding a new replica is `--set replicaCount=5`, not editing five places.
- Two environments = two `-f` files = same chart.
- The schema catches `replicaCount=zero` *before* anything touches the cluster.

</v-clicks>

---
layout: section
---

# Wrap-up

---

# What you can do now

<v-clicks>

- Write a chart from scratch and explain every line.
- Use Sprig and the built-in objects fluently.
- Validate values with a schema and catch errors before render.
- Package and publish a chart to an OCI registry.

</v-clicks>

---

# What's still hard

<v-clicks>

- Three environments, same chart — how to organise without copy-pasted values files?
- Where do secret values **really** live? Not in git, not in plain Secrets.
- The chart upgrades automatically when you push to git — how?
- Drift: someone edited a Deployment by hand. Helm doesn't undo it on its own.

</v-clicks>

<v-click>

Lesson 4 — delivery patterns. We answer all four.

</v-click>

---
layout: center
class: text-center
---

# Next: delivery patterns

Lesson 4 — library/umbrella charts, multi-env strategies, secrets, GitOps with Flux.
