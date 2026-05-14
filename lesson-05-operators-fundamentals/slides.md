---
theme: seriph
title: Devops e Automazione
info: Lesson 5 of 6 — Helm & Operators
class: text-center
highlighter: shiki
transition: slide-left
mdc: true
---

# Lesson 5
## Operators & CRDs Fundamentals

4 hours · the pattern, the API, four real operators

---

# Where we left off

End of Lesson 4: Helm packages and ships manifests, GitOps reconciles them.

But Helm can't:

<v-clicks>

- React to events on its own. It runs when called.
- Encode domain knowledge: *"the primary just failed, promote replica 2"*.
- Reject an incoming API request because it violates a tenant boundary.
- Hold state machines: *"we're mid-backup, queue new writes for later"*.

</v-clicks>

<v-click>

That's the operator's job. Today we look at four real ones.

</v-click>

---

# Today

Four hours, three blocks:

<v-clicks>

- **Block 1 (≈85 min)** — The operator pattern · extending the API (CRDs **+ admission webhooks**) · CRD anatomy in detail.
- **Block 2 (≈75 min)** — Controllers (informers, queues, reconcile) · operator architecture · ecosystem & frameworks · live cert-manager.
- **Block 3 (≈70 min)** — Three operators, three patterns: CloudNativePG with backup/restore · Capsule (webhooks in action) · Kamaji (control planes as workloads).

</v-clicks>

This is a *consuming* lesson. Writing operators is Lesson 6.

---
layout: two-cols
---

# Agenda

::right::

1. The operator pattern
2. Extending the API: CRDs & webhooks
3. CRD anatomy

*— break —*

4. Controllers & operator architecture
5. Ecosystem & frameworks
6. cert-manager (in-line demo)

*— break —*

7. **Hands-on:** CloudNativePG + backup/restore
8. **Hands-on:** Capsule (the webhook story)
9. **Hands-on:** Kamaji
10. Wrap-up

---
layout: section
---

# Part 1
## The operator pattern

≈ 15 minutes

---

# The Operator pattern, in one sentence

> **An operator is software that runs in your cluster and behaves like a human operator would.**

<v-clicks>

- A human ops engineer is a state machine: read the system, decide, act.
- The operator pattern says: encode that loop as a controller, attach it to a CRD.
- "Operator" is not a technology. It's a *pattern*. Kubebuilder, Operator SDK, controller-runtime are means.

</v-clicks>

---

# You've already used operators

<v-clicks>

- The **Deployment** controller is one — reconciles ReplicaSets and Pods.
- **cert-manager** is one — turns `Certificate` into `Secret`.
- Flux's **Helm-Controller** is one — turns `HelmRelease` into a Helm release.

</v-clicks>

<v-click>

The only thing that makes "operators" different from built-in controllers is that *you can write them*.

</v-click>

---

# Why now, and not in 2015

Kubernetes shipped with a fixed set of resources. Adding a new abstraction used to be hard.

<v-clicks>

- Pre-2017: fork the API server or run an aggregated one. Painful.
- 2017 (CRDs go GA): `kubectl apply` a CRD, the API server learns a new type. Trivial.
- 2018 (CoreOS): "the Operator pattern" gets a name.
- Today: ~3000 operators on OperatorHub alone.

</v-clicks>

<v-click>

CRDs made operators cheap enough to be everywhere.

</v-click>

---

# Recap from Lesson 1 — the model

```text
forever:
    desired = api.get(myResource).spec
    actual  = world.observe(myResource)
    if desired == actual:
        wait for the next event
    else:
        try to close the gap
        update status
```

<v-clicks>

- Same loop for the Deployment controller as for your custom one.
- Level-triggered: the controller can crash, restart, re-read desired, converge.
- Idempotency required: same loop may run thousands of times per minute.

</v-clicks>

---
layout: section
---

# Part 2
## Extending the Kubernetes API

≈ 30 minutes · two mechanisms you'll meet, one in depth

---

# Three ways to extend Kubernetes

The API server is extensible in three layers:

| Layer | What you add | When to reach for it |
|-------|--------------|----------------------|
| **CRDs** | New resource types | 99% of operators |
| **Aggregated API servers** | A separate API service backing some resources | Rare — bespoke storage, non-etcd backend |
| **Admission webhooks** | Code in the *request path* for any resource | Defaulting, validation, policy, mutation |

<v-click>

CRDs and webhooks travel together. Aggregated API servers you may never write.

</v-click>

---

# Aggregated API servers, briefly

<v-clicks>

- The API server registers an `APIService` resource pointing at your service.
- The API server **proxies** requests for that group/version to your code.
- Your code answers — it doesn't have to use etcd. Could be a database, a remote system, anything.
- Used by `metrics.k8s.io`, `custom.metrics.k8s.io`, some hosted Kubernetes APIs.

</v-clicks>

<v-click>

You'll *use* aggregated APIs (every time you run `kubectl top`) but you'll almost never *write* one.

</v-click>

---

# CRDs in one slide

```yaml
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: greetings.example.com
spec:
  group: example.com
  scope: Namespaced
  names:
    kind: Greeting
    plural: greetings
    singular: greeting
    shortNames: [greet]
  versions:
  - name: v1alpha1
    served: true
    storage: true
    schema:
      openAPIV3Schema: { ... }
```

<v-click>

`kubectl apply` this and the API server learns about `Greeting`. No restarts, no compilation.

</v-click>

---
layout: section
---

# Admission webhooks

What runs between your `kubectl apply` and etcd.

---

# The admission chain

```mermaid
flowchart LR
  K[kubectl apply] --> API[API server]
  API --> AUTH[AuthN / AuthZ]
  AUTH --> MUT[Mutating<br/>admission]
  MUT --> SCH[Schema<br/>validation]
  SCH --> VAL[Validating<br/>admission]
  VAL --> ETCD[(etcd)]
  ETCD --> CTRL[Controllers<br/>watch]
```

<v-clicks>

- **Mutating** admission runs first. Webhooks here can *modify* the object (inject sidecars, set defaults).
- Schema validation runs (your CRD's OpenAPI schema, built-in resource schemas).
- **Validating** admission runs last. Webhooks here can only *accept or reject*.
- Then etcd. Only after etcd do controllers see the change.

</v-clicks>

---

# Two configuration resources

Webhooks register themselves via two cluster-scoped objects:

<div class="grid grid-cols-2 gap-6">

<div>

### `MutatingWebhookConfiguration`

```yaml
apiVersion: admissionregistration.k8s.io/v1
kind: MutatingWebhookConfiguration
metadata: { name: capsule-mwc }
webhooks:
- name: namespace.capsule.clastix.io
  clientConfig:
    service:
      name: capsule-webhook
      namespace: capsule-system
      path: /mutate
    caBundle: <PEM>
  rules:
  - operations: [CREATE]
    apiGroups: [""]
    apiVersions: [v1]
    resources: [namespaces]
  failurePolicy: Fail
  sideEffects: None
  admissionReviewVersions: [v1]
```

</div>

<div>

### `ValidatingWebhookConfiguration`

Same shape. Different intent — accept/reject only.

```yaml
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingWebhookConfiguration
metadata: { name: capsule-vwc }
webhooks:
- name: ns.capsule.clastix.io
  ...
  rules:
  - operations: [CREATE, UPDATE]
    apiGroups: [""]
    apiVersions: [v1]
    resources: [namespaces]
  failurePolicy: Fail
```

</div>

</div>

---

# Anatomy of a webhook rule

```yaml
rules:
- operations: [CREATE, UPDATE]    # what verb to intercept
  apiGroups:   [""]               # which API group
  apiVersions: [v1]               # which version
  resources:   [namespaces]       # which kind (plural)
  scope: "*"                      # Cluster / Namespaced / *
clientConfig:
  service:                        # the webhook receiver
    name: capsule-webhook
    namespace: capsule-system
    path:  /validate
  caBundle: <PEM CA cert>         # API server uses this to verify TLS
failurePolicy: Fail               # webhook down → Fail or Ignore
timeoutSeconds: 10                # default 10, max 30
sideEffects: None                 # promises about side effects in dry-run
admissionReviewVersions: [v1]
namespaceSelector: {}             # optional: limit by namespace labels
objectSelector:    {}             # optional: limit by object labels
```

<v-click>

Webhooks intercept *any* resource — built-in or custom. They're the Kubernetes way to say "my code runs in the request path".

</v-click>

---

# The mental model

| Reconciler | Webhook |
|------------|---------|
| Runs **after** the object is in etcd | Runs **before** the object reaches etcd |
| Async; eventual consistency | Sync; in the request's critical path |
| Can be slow, retried forever | Has 10–30s, then `failurePolicy` decides |
| Updates the cluster to match spec | Decides whether the spec is *allowed* |

<v-clicks>

- A controller answers *"make the world look like this"*.
- A webhook answers *"is this even a legal thing to say?"*.
- A real operator usually ships both.

</v-clicks>

---

# `failurePolicy`: the most dangerous knob

```yaml
failurePolicy: Fail    # webhook unreachable → request denied
failurePolicy: Ignore  # webhook unreachable → request allowed
```

<v-clicks>

- `Fail` is correct for *correctness-critical* webhooks: tenant isolation, policy.
- `Ignore` is correct for *advisory* webhooks: nice-to-have defaulting.
- Set `Fail` on a webhook served by *one* pod with no readiness probe → the next pod restart breaks `kubectl create namespace`. Cluster-wide.

</v-clicks>

<v-click>

We'll feel this live in the Capsule demo.

</v-click>

---
layout: section
---

# CRD anatomy in detail

≈ 25 minutes

---

# Group · Version · Kind · Resource

Every Kubernetes resource is addressed by **GVK**:

```yaml
apiVersion: apps/v1                # GROUP/VERSION  (group="apps", version="v1")
kind: Deployment                   # KIND
```

And by **GVR** (group/version/resource — what URLs use):

```
/apis/apps/v1/namespaces/demo/deployments
       ^---^  ^^         ^---^  ^---------^
       group  ver        ns      resource (plural)
```

<v-click>

A CRD declares all four. Naming consistency matters — `kind: Greeting` ↔ `resource: greetings`.

</v-click>

---

# `versions`: how a CRD evolves

```yaml
spec:
  versions:
  - name: v1alpha1
    served: true          # API server serves this version
    storage: false        # NOT the storage version anymore
    deprecated: true
  - name: v1beta1
    served: true
    storage: true         # this is what etcd stores
    schema: { ... }
```

<v-clicks>

- One version is the **storage** version. Etcd holds objects in that schema.
- Others are *served* — the API server converts on read/write.
- Conversion is no-op by default; non-trivial differences need a **conversion webhook**.
- Same contract that lets old `apps/v1beta1/Deployment` keep working long after deprecation.

</v-clicks>

---

# `scope`: cluster or namespaced

```yaml
scope: Namespaced   # most CRs — Greeting, Certificate, Cluster
# vs
scope: Cluster      # cluster-wide — Tenant (Capsule), ClusterIssuer (cert-manager)
```

<v-clicks>

- Choose `Namespaced` unless your resource genuinely doesn't belong to a namespace.
- Cluster-scoped resources need `ClusterRole`, not `Role`, in their RBAC.
- Some operators ship both: cert-manager has `Issuer` (namespaced) **and** `ClusterIssuer`.

</v-clicks>

---

# The schema

OpenAPI v3 inside the CRD:

```yaml
schema:
  openAPIV3Schema:
    type: object
    required: [spec]
    properties:
      spec:
        type: object
        required: [message]
        properties:
          message:
            type: string
            minLength: 1
            maxLength: 140
          audience:
            type: string
            enum: [world, course, instructor]
            default: world
```

<v-clicks>

- Types, required, enums, min/max, defaults, regex (`pattern`).
- Defaults apply at admission time: missing field → server-side default.
- `required` rejects missing fields before storage.
- This *is* your CR's contract. Treat it like a function signature.

</v-clicks>

---

# Subresources

Two: `status` and `scale`.

```yaml
subresources:
  status: {}
  scale:
    specReplicasPath: .spec.replicas
    statusReplicasPath: .status.replicas
```

<v-clicks>

- With `status: {}`, the `/status` subresource gets its own RBAC — controllers update it without RBAC on the main resource.
- `spec` updates by users *don't* touch `status`. `status` updates by the controller *don't* touch `spec`. Cleaner ownership.
- `scale` lets `kubectl scale` work on your CR.

</v-clicks>

---

# `additionalPrinterColumns`

What `kubectl get` shows:

```yaml
additionalPrinterColumns:
- { name: Message,  type: string,  jsonPath: .spec.message }
- { name: Audience, type: string,  jsonPath: .spec.audience }
- { name: Greeted,  type: boolean, jsonPath: .status.greeted }
- { name: Age,      type: date,    jsonPath: .metadata.creationTimestamp }
```

```
$ kubectl get greetings
NAME    MESSAGE                       AUDIENCE   GREETED   AGE
hello   Hello from the API server     course     true      2m
```

<v-click>

Adding these is two minutes' work and changes the UX of your CR dramatically.

</v-click>

---

# CEL validations (the modern way)

Beyond schema types: arbitrary expressions in CEL.

```yaml
properties:
  spec:
    x-kubernetes-validations:
    - rule: "self.audience != 'instructor' || size(self.message) > 10"
      message: "An instructor greeting must be longer than 10 chars"
    - rule: "has(self.replicas) ? self.replicas <= 5 : true"
      message: "Replicas cannot exceed 5"
```

<v-clicks>

- Runs at admission. No webhook needed.
- Cross-field invariants, list constraints, transition rules.
- Beats validation webhooks for the common cases (no service to host, no TLS, no `failurePolicy` to worry about).

</v-clicks>

---

# Live: define a Greeting CRD

```bash
kubectl apply -f demo/greeting/crd.yaml
kubectl get crd greetings.example.com
kubectl explain greeting.spec
```

Now create one:

```bash
kubectl apply -f demo/greeting/instance.yaml
kubectl get greetings
```

<v-click>

We have a CRD. We have an instance. **Nothing else happens** — there is no controller. The API server stores our object and waits.

</v-click>

---

# What just happened

<v-clicks>

- `kubectl apply -f crd.yaml`: registered the new type.
- `kubectl get greetings` worked: the API server knows the resource now.
- `kubectl apply -f instance.yaml`: object stored in etcd with our schema.
- `.status.greeted` stays `false` forever — no controller writes it.

</v-clicks>

<v-click>

A CRD is a *contract*. A controller is what *honours* it. Block 2.

</v-click>

---
layout: center
class: text-center
---

# Break

10 minutes.

---
layout: section
---

# Part 3
## Controllers

≈ 25 minutes

---

# A controller, structurally

```go
func (r *MyReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
    var obj v1alpha1.MyKind
    if err := r.Get(ctx, req.NamespacedName, &obj); err != nil {
        return ctrl.Result{}, client.IgnoreNotFound(err)
    }

    // 1. read the world
    // 2. compare spec to actual
    // 3. act to close the gap
    // 4. update status

    return ctrl.Result{}, nil
}
```

<v-clicks>

- One function. One object at a time.
- `Reconcile` doesn't care *why* it was called.
- Returns `Result{}` (done) or a requeue.

</v-clicks>

<v-click>

You'll write this signature in Lesson 6.

</v-click>

---

# Informers, watches, lists

```mermaid
flowchart LR
  API[API server] -->|watch stream| INF[Informer]
  INF -->|deltas| WQ[Work queue]
  WQ -->|key| REC[Reconcile]
  REC -->|read cached| CACHE[(Local cache)]
  REC -->|writes| API
  INF -->|fills| CACHE
```

<v-clicks>

- **Informer** — opens a long-lived watch, builds a local cache, emits add/update/delete events.
- **Cache** — controllers `Get` from the cache, not the API server. Reads are free.
- **Work queue** — events become resource keys, deduplicated. Reconciler pops keys.
- **Resync** — periodically replays every cached object into the queue. The level-triggered safety net.

</v-clicks>

---

# Work queue mechanics

<v-clicks>

- Keys (`namespace/name`) only — not objects. Stale snapshots are not re-processed.
- Same key enqueued twice while processing → deduplicated.
- **Rate limiting** built in: failed reconciles back off exponentially.
- **Max retries** before a key is forgotten — configurable.

</v-clicks>

<v-click>

Net effect: the controller is *event-driven* in the fast path and *level-triggered* in the slow path. You get both safeties.

</v-click>

---

# Level-triggered, deeper

Edge-triggered systems lose events. Level-triggered systems can't.

<v-clicks>

- Controller crashes mid-reconcile → resync re-enqueues the key on restart.
- API server is down for 10 minutes → next watch resumes from a resourceVersion or does a full LIST.
- Event delivery is at-least-once. Idempotency is the controller's job.
- This is why your Reconcile must be safe to run a thousand times.

</v-clicks>

---

# Ownership and garbage collection

```yaml
apiVersion: apps/v1
kind: ReplicaSet
metadata:
  name: web-abc
  ownerReferences:
  - apiVersion: apps/v1
    kind: Deployment
    name: web
    uid: 1234...
    controller: true
    blockOwnerDeletion: true
```

<v-clicks>

- A child object points at its parent via `ownerReferences`.
- Delete the parent → kube-controller-manager garbage-collects the children.
- `controller: true` says "this owner is the canonical controller of me".
- Your operator sets this every time it creates a child object.

</v-clicks>

---

# Finalizers (intro)

A list of strings on `.metadata.finalizers`:

```yaml
metadata:
  name: orders
  finalizers:
  - cnpg.io/release-backup
```

<v-clicks>

- Delete request → API server sets `deletionTimestamp` but **does not** remove the object.
- Object stays until *every finalizer* is removed.
- Your controller does cleanup (release external resources, snapshot, etc.) and then removes its finalizer.
- Only then does the object disappear.

</v-clicks>

<v-click>

You'll write one in Lesson 6.

</v-click>

---
layout: section
---

# Part 4
## Operator architecture

≈ 20 minutes

---

# A real operator ships three things

```mermaid
flowchart LR
  USR[kubectl apply<br/>my CR] --> API[API server]
  API -->|admission| WH[Webhooks<br/>served by operator]
  API <-->|watch| CTRL[Controller<br/>served by operator]
  CTRL -->|creates / updates| K8S[Kubernetes<br/>objects]
  K8S -.- API
```

<v-clicks>

- **CRDs** — new resource types.
- **Controllers** — code that watches and reconciles those types.
- **Webhooks** — code that gates writes at admission time.

</v-clicks>

<v-click>

Plus RBAC, deployment manifests, and an installer (Helm chart, OLM bundle, plain YAML).

</v-click>

---

# Operator Capability Levels

Defined by the Operator Framework. Useful for sizing operators:

| Level | What it does |
|-------|--------------|
| **L1 – Basic install** | Provision, configure, run |
| **L2 – Seamless upgrades** | Version upgrades without data loss |
| **L3 – Full lifecycle** | Backup, restore, fail-over, scaling |
| **L4 – Deep insight** | Metrics, alerts, log streaming |
| **L5 – Auto pilot** | Auto-tuning, anomaly detection, auto-scaling |

<v-clicks>

- cert-manager: L3.
- CloudNativePG: L4–L5.
- Most in-house operators: L1–L2.

</v-clicks>

<v-click>

Higher level ≠ better. Match the level to the operational burden of the underlying system.

</v-click>

---

# Frameworks landscape

<div class="grid grid-cols-2 gap-6">

<div>

**Code-first (Go)**
- **Kubebuilder** — official, controller-runtime under the hood
- **Operator SDK** — Red Hat, builds on Kubebuilder

**Non-Go**
- **KOPF** — Python
- **Java Operator SDK**
- **shell-operator** — bash

</div>

<div>

**Declarative**
- **Helm-based operator** — Helm chart + lifecycle hooks
- **Ansible-based operator** — Ansible playbook + CRDs
- **Metacontroller** — webhooks-as-controllers
- **KUDO** — declarative operator definitions

</div>

</div>

<br>

<v-click>

For Lesson 6 we'll use **Kubebuilder** — most common, best documented, the one your colleagues use.

</v-click>

---

# Kubebuilder & controller-runtime

```
your code
  ↓ uses
controller-runtime  (Go library: Reconciler, Manager, Webhook)
  ↓ uses
client-go           (Kubernetes API client, informers, work queues)
  ↓ talks to
API server
```

<v-clicks>

- `controller-runtime` is the library; `Kubebuilder` is the scaffolding tool that uses it.
- "Operator SDK" is essentially Kubebuilder with extra packaging.
- Knowing controller-runtime is portable across both.

</v-clicks>

---

# Helm- and Ansible-based operators

When you don't need code-level control:

<v-clicks>

- **Helm-based** — your operator *is* a chart. The Operator SDK wraps it as a controller.
- **Ansible-based** — your operator runs an Ansible playbook per reconcile.
- Useful for: "I have a chart and I want it to react to a CR"; no Go needed.

</v-clicks>

<v-click>

Trade-off: simpler to write, less expressive. No webhooks, no fine-grained reconcile control.

</v-click>

---

# OLM — the Operator Lifecycle Manager

OLM is itself an operator-of-operators:

<v-clicks>

- A **CatalogSource** points at an OCI image holding a catalog of bundles.
- An **Operator** package has **Channels** (`stable`, `beta`, …).
- A **Subscription** says "install this operator, follow this channel".
- An **InstallPlan** records what's about to be applied; can be auto-approved.

</v-clicks>

---

# Where you'll meet OLM

<v-clicks>

- **OpenShift** ships OLM out of the box. Almost every operator on OpenShift is OLM-managed.
- **Upstream Kubernetes** doesn't. Most installs use Helm.
- **OperatorHub.io** publishes OLM bundles. The same operators also have Helm charts.

</v-clicks>

<v-click>

Today's lab uses Helm. OLM appears more in Lesson 6 as a packaging option.

</v-click>

---
layout: section
---

# Part 5
## In-line demo: cert-manager

≈ 10 minutes · see all of Block 1 + 2 at once

---

# Why cert-manager first

The smallest operator that shows every concept we just covered:

<v-clicks>

- **CRDs**: `Issuer`, `Certificate`, `CertificateRequest`, `Order`, `Challenge`.
- **Controller chain**: each CRD has its own controller; they cascade.
- **Derived resource**: `Certificate` → `Secret` (with `tls.crt`/`tls.key`).
- **Webhooks**: validates `Certificate` spec at admission.
- **Self-heals**: delete the Secret, watch it return.

</v-clicks>

---

# Install

```bash
helm repo add jetstack https://charts.jetstack.io
helm repo update

helm install cert-manager jetstack/cert-manager \
  -n cert-manager --create-namespace \
  -f demo/cert-manager/values.yaml \
  --wait
```

```bash
kubectl get crd | grep cert-manager.io
kubectl get validatingwebhookconfiguration | grep cert-manager
kubectl get mutatingwebhookconfiguration   | grep cert-manager
```

<v-click>

A controller, a set of CRDs, and webhooks. Same shape we just diagrammed.

</v-click>

---

# Apply an Issuer and a Certificate

```bash
kubectl apply -f demo/cert-manager/issuer.yaml
kubectl apply -f demo/cert-manager/certificate.yaml

kubectl get certificate hello-tls
kubectl describe certificate hello-tls   # watch events
kubectl get secret hello-tls -o yaml     # tls.crt + tls.key
```

<v-clicks>

- `Certificate` is *your* desired state.
- `Secret hello-tls` is the *derived* state — created by the controller.
- The controller wrote `.status.conditions` on the Certificate: `Ready=True`.

</v-clicks>

---

# The self-healing demo

```bash
kubectl delete secret hello-tls
kubectl get secret hello-tls -w
# ... appears again within seconds
```

<v-clicks>

- The Certificate's spec didn't change.
- The controller's watch fired on the Secret's deletion (cert-manager owns it via ownerReferences).
- Reconcile decided "actual ≠ desired", re-issued, wrote the Secret.
- Level-triggered self-healing, live.

</v-clicks>

<v-click>

We've now seen every concept in Block 1 + 2 produce something visible. Time for the deep ones.

</v-click>

---
layout: center
class: text-center
---

# Break

10 minutes.

Then: three operators, three patterns.

---
layout: section
---

# Block 3
## Three operators, three patterns

≈ 70 minutes

---

# A note before we start

Three of today's four operators are made by my employer (Clastix).
I'm not here to sell them — I'm here because:

<v-clicks>

- I can show you the *inside* of these in Lesson 6.
- Capsule + Kamaji together show two opposite takes on multi-tenancy.
- CloudNativePG (community-driven) is the marquee demo of operator value.

</v-clicks>

<v-click>

Where I'm biased, I'll say so.

</v-click>

---
layout: section
---

# CloudNativePG with backup & restore

≈ 30 minutes

---

# Why this is the headline demo

PostgreSQL backup + restore is the canonical *tedious* operations task:

<v-clicks>

- Configure backup tool (`pg_basebackup`, `barman`, `pgbackrest`).
- Configure WAL archiving.
- Test restoration *occasionally* (most teams: never).
- Coordinate restore in a fresh cluster: provision, configure recovery, point at WAL archive.
- Verify data.

</v-clicks>

<v-click>

CNPG encodes all of this. A `Cluster` + a `Backup` + a `Cluster` with `bootstrap.recovery`. **Three YAML files** vs hours of runbook.

</v-click>

---

# Architecture for the demo

```mermaid
flowchart LR
  CLUSTER[Cluster CR<br/>orders] -->|writes WAL| MINIO[(MinIO<br/>S3-compatible)]
  BACKUP[Backup CR<br/>orders-manual-1] -->|base backup| MINIO
  RESTORED[Cluster CR<br/>orders-restored<br/>bootstrap.recovery] -->|reads WAL + backup| MINIO
```

<v-clicks>

- MinIO stands in for S3 — same protocol, runs in the cluster.
- WAL is streamed continuously; base backups are taken on demand.
- Restoration is "spawn a new Cluster with `bootstrap.recovery: { source: orders }`".

</v-clicks>

---

# Install MinIO and CNPG

```bash
# MinIO as the S3 target
helm repo add bitnami https://charts.bitnami.com/bitnami
helm install minio bitnami/minio \
  -n minio --create-namespace \
  -f demo/cnpg/minio-values.yaml \
  --wait

# CloudNativePG operator
helm repo add cnpg https://cloudnative-pg.github.io/charts
helm install cnpg cnpg/cloudnative-pg \
  -n cnpg-system --create-namespace \
  --wait

kubectl get crd | grep cnpg.io
```

---

# Create the cluster with backup configured

```bash
kubectl apply -f demo/cnpg/credentials.yaml     # ns + MinIO creds Secret
kubectl apply -f demo/cnpg/cluster.yaml         # the Cluster

kubectl -n cnpg-demo get cluster -w             # wait for "Cluster in healthy state"
kubectl -n cnpg-demo get pods
```

The Cluster spec contains `spec.backup.barmanObjectStore` pointing at MinIO. CNPG handles WAL archiving automatically once that's set.

<v-click>

```bash
# verify WAL files are landing in MinIO
kubectl -n minio exec -it minio-0 -- mc ls local/backups/orders/
```

</v-click>

---

# Insert data

```bash
# get the auto-generated app credentials
PGPASSWORD=$(kubectl -n cnpg-demo get secret orders-app \
  -o jsonpath='{.data.password}' | base64 -d)

kubectl -n cnpg-demo exec -it orders-1 -- psql -U app -d orders -c \
  "CREATE TABLE invoices (id serial primary key, customer text, amount int);
   INSERT INTO invoices (customer, amount) VALUES ('Alice', 100), ('Bob', 250);
   SELECT * FROM invoices;"
```

<v-click>

Two rows of data. Now snapshot it.

</v-click>

---

# Take a Backup

```bash
kubectl apply -f demo/cnpg/backup.yaml
kubectl -n cnpg-demo get backups -w
# wait for status.phase: completed
```

The Backup CR:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Backup
metadata: { name: orders-manual-1, namespace: cnpg-demo }
spec:
  cluster: { name: orders }
  method: barmanObjectStore
```

<v-click>

Files in MinIO:

```bash
kubectl -n minio exec -it minio-0 -- mc ls -r local/backups/orders/
```

You'll see WAL files **and** a base backup folder.

</v-click>

---

# Wreck the cluster

```bash
kubectl -n cnpg-demo delete cluster orders
kubectl -n cnpg-demo get pvc            # PVCs survive — CNPG's deletion policy
kubectl -n cnpg-demo delete pvc --all   # really gone now
```

<v-click>

The data we just wrote? Lost from the cluster. But it's all in MinIO.

</v-click>

---

# Restore from backup

```bash
kubectl apply -f demo/cnpg/restored-cluster.yaml
kubectl -n cnpg-demo get cluster orders-restored -w
```

The recovery `Cluster`:

```yaml
spec:
  instances: 1
  bootstrap:
    recovery: { source: orders }
  externalClusters:
  - name: orders
    barmanObjectStore: { ... same as original ... }
```

<v-click>

The operator: pulls the base backup, replays WAL, brings PostgreSQL up, marks the Cluster ready.

</v-click>

---

# Verify

```bash
PGPASSWORD=$(kubectl -n cnpg-demo get secret orders-restored-app \
  -o jsonpath='{.data.password}' | base64 -d)

kubectl -n cnpg-demo exec -it orders-restored-1 -- psql -U app -d orders -c \
  "SELECT * FROM invoices;"
```

```
 id | customer | amount
----+----------+--------
  1 | Alice    |    100
  2 | Bob      |    250
```

<v-clicks>

- Same data. Different cluster. Three YAML files.
- This is **L4 Operator capability** in action.
- Nobody on call did anything except `kubectl apply`.

</v-clicks>

---
layout: section
---

# Capsule

≈ 15 minutes · the webhook story

---

# Why Capsule is the webhook lesson

Most of what Capsule does is *prevent things from happening*. That's webhook territory.

<v-clicks>

- A user creates a namespace outside their tenant prefix → **denied**.
- A user requests a quota larger than their tenant allows → **denied**.
- A user creates a NetworkPolicy that opens cross-tenant traffic → **denied**.
- None of these "react after the fact". They reject at admission.

</v-clicks>

<v-click>

The Capsule controller has work to do too (cascading RBAC, etc.) but the *user-visible* behaviour comes from webhooks.

</v-click>

---

# Install Capsule

```bash
helm repo add projectcapsule https://projectcapsule.github.io/charts
helm install capsule projectcapsule/capsule \
  -n capsule-system --create-namespace \
  --wait
```

```bash
kubectl get crd | grep capsule
kubectl get validatingwebhookconfiguration | grep capsule
kubectl get mutatingwebhookconfiguration   | grep capsule
```

<v-click>

Note the **two** webhook configurations. Capsule's enforcement happens there.

</v-click>

---

# Create a Tenant

```bash
kubectl apply -f demo/capsule/tenant.yaml
```

```yaml
apiVersion: capsule.clastix.io/v1beta2
kind: Tenant
metadata: { name: alice }
spec:
  owners:
  - { name: alice, kind: User }
  namespaceOptions: { quota: 3 }
  resourceQuotas:
    items:
    - hard: { cpu: "2", memory: 4Gi, pods: "10" }
```

<v-click>

`Tenant` is **cluster-scoped**. It governs everything the user `alice` can do.

</v-click>

---

# Become alice

```bash
# Mint a client cert for User alice
./demo/capsule/tenant-user-kubeconfig.sh alice
export KUBECONFIG=$PWD/alice.kubeconfig

kubectl auth whoami
# Username: alice
```

Now everything is from alice's perspective.

---

# Allowed action

```bash
kubectl create ns alice-app-1
# namespace/alice-app-1 created

kubectl get ns -l capsule.clastix.io/tenant=alice
```

<v-click>

The webhook **mutated** the namespace before storage — added the tenant label, set the ownerReference back to the Tenant. The controller later cascaded RBAC into it.

</v-click>

---

# Forbidden action — the webhook in action

```bash
kubectl create ns alice-app-2
kubectl create ns alice-app-3
kubectl create ns alice-app-4   # over the quota of 3

# Error from server (Forbidden): admission webhook
# "ns.capsule.clastix.io" denied the request:
# tenant alice has reached the namespace quota
```

<v-clicks>

- Look at the error: `admission webhook "..." denied the request`.
- This is **not** RBAC (which would read `forbidden: cannot create resource`).
- The request reached admission and the validating webhook said no.
- Different mechanism, different error class.

</v-clicks>

---

# The `failurePolicy` demo

The webhook is served by the Capsule controller pod. What if it's down?

```bash
unset KUBECONFIG    # back to admin

# scale Capsule controller to zero
kubectl -n capsule-system scale deploy capsule-controller-manager --replicas=0

export KUBECONFIG=$PWD/alice.kubeconfig
kubectl create ns alice-attempt
# Error: failed calling webhook "ns.capsule.clastix.io":
#        ... connect: connection refused
```

<v-clicks>

- `failurePolicy: Fail` (the default for correctness-critical webhooks).
- Request denied because the webhook is unreachable.
- Cluster-wide namespace creation is broken until the webhook comes back.

</v-clicks>

<v-click>

```bash
unset KUBECONFIG
kubectl -n capsule-system scale deploy capsule-controller-manager --replicas=1
```

</v-click>

---

# Why this matters

<v-clicks>

- **Webhooks are in the critical path of the API server.**
- `failurePolicy: Fail` is correct for policy — but only if the webhook is highly available.
- Operators ship multiple replicas of their webhook server for exactly this reason.
- This is the part of operator architecture that takes clusters down when it fails.

</v-clicks>

---
layout: section
---

# Kamaji

≈ 15 minutes · control planes as workloads

---

# The opposite multi-tenancy stance

| | Capsule | Kamaji |
|--|---------|--------|
| **Tenants share** | one API server | nothing |
| **Each tenant gets** | a slice of one namespace | their own kube-apiserver (running as pods) |
| **Enforcement** | webhooks + RBAC | hard — they have their own etcd / datastore |
| **Tenant kubeconfig points at** | the shared API | their dedicated API |

<v-click>

Same problem (multi-tenancy), two architectures.

</v-click>

---

# How Kamaji works

```mermaid
flowchart LR
  TCP[TenantControlPlane CR] --> KAM[Kamaji<br/>controller]
  KAM -->|creates| PODS[apiserver pod<br/>controller-manager pod<br/>scheduler pod]
  KAM -->|creates| SVC[NodePort/LB Service]
  KAM -->|provisions| DB[(datastore<br/>etcd / Postgres / NATS)]
  PODS -.- DB
  USR[tenant user] -->|talks to| SVC
```

<v-clicks>

- One CR turns into 3 pods + a Service + a datastore record.
- The tenant's "Kubernetes" is the apiserver pod.
- The host cluster runs the pods; the tenant cluster runs no node of its own (attach workers separately if needed).

</v-clicks>

---

# Install Kamaji

```bash
helm repo add clastix https://clastix.github.io/charts
helm install kamaji clastix/kamaji \
  -n kamaji-system --create-namespace \
  --wait
# Kamaji needs a datastore — etcd is bundled by the chart for the lab.

kubectl get crd | grep kamaji
kubectl create ns kamaji-tenants
```

---

# Create a TenantControlPlane

```bash
kubectl apply -f demo/kamaji/tcp.yaml
kubectl -n kamaji-tenants get tcp -w
# wait for status.kubernetesResources.version: ...

kubectl -n kamaji-tenants get pods
# tenant-01-apiserver-...
# tenant-01-controller-manager-...
# tenant-01-scheduler-...
```

<v-click>

Three pods, one service, one PVC. That's the entire "Kubernetes" for tenant-01.

</v-click>

---

# kubeconfig for the tenant cluster

```bash
kubectl -n kamaji-tenants get secret tenant-01-admin-kubeconfig \
  -o jsonpath='{.data.admin\.conf}' | base64 -d > tenant-01.kubeconfig

KUBECONFIG=tenant-01.kubeconfig kubectl get nodes
# No resources found
```

<v-clicks>

- No nodes — the tenant cluster has a control plane but no workers.
- In real use you'd attach worker nodes (Cluster API integration) or run workloads on a host cluster pool.
- For this demo: the point is to *see the API server is real*.

</v-clicks>

---

# It's a real Kubernetes

```bash
KUBECONFIG=tenant-01.kubeconfig kubectl api-resources --no-headers | wc -l
# ~60

KUBECONFIG=tenant-01.kubeconfig kubectl create deploy hello --image=nginx --replicas=2
# created — though Pending forever, no nodes

KUBECONFIG=tenant-01.kubeconfig kubectl get deploy
```

<v-click>

The control plane works. The operator turned one CR into a full Kubernetes you can `kubectl` against.

</v-click>

---
layout: section
---

# Wrap-up

---

# Three patterns, contrasted

| Operator | The pattern |
|----------|-------------|
| **cert-manager** | Derive resources from a declarative spec; chain CRDs |
| **CloudNativePG** | Encode an SRE state machine; backup, recover, fail over |
| **Capsule** | Govern at admission via webhooks; reject what's not allowed |
| **Kamaji** | Provision *Kubernetes itself* as a workload |

<v-click>

Different shapes of "encoded operations knowledge". All four ship CRDs + controllers + webhooks. All four are something you could write.

</v-click>

---

# What you can do now

<v-clicks>

- Read any operator's CRDs and predict what its controller will do.
- Distinguish a controller's effect (asynchronous, eventual) from a webhook's (synchronous, in the request path).
- Spot the three operator pieces (CRDs, controller, webhooks) in any project on OperatorHub.
- Recognise when an operator's `failurePolicy: Fail` is about to bite you.

</v-clicks>

---

# What's still in front of you

<v-clicks>

- You haven't written one yet.
- You haven't picked a framework.
- You haven't dealt with the webhook TLS / cert rotation problem.
- You haven't built a reconcile loop with retries, finalizers, status updates, and tests.

</v-clicks>

<v-click>

That's Lesson 6 — Kubebuilder in Go, end-to-end.

</v-click>

---
layout: center
class: text-center
---

# Next: building an operator

Lesson 6 — Kubebuilder · `Reconcile` · finalizers · webhooks in Go · RBAC · testing.

You write code that does what cert-manager does, only smaller.
