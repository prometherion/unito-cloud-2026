---
theme: seriph
title: Devops e Automazione
info: Lesson 1 of 6 — Helm & Operators
class: text-center
highlighter: shiki
transition: slide-left
mdc: true
---

# Lesson 1
## Kubernetes Crash Course

4 hours · foundations for everything that follows

---

# Today

Four hours, three blocks:

<v-clicks>

- **Block 1 (≈85 min)** — Why containers aren't enough; cluster anatomy; the one mental model that runs through the whole course.
- **Block 2 (≈75 min)** — Workloads, networking, configuration, secrets, `kubectl`.
- **Block 3 (≈70 min)** — Hands-on lab + wrap-up.

</v-clicks>

We assume you've used Docker. We assume nothing about Kubernetes.

---
layout: two-cols
---

# Agenda


::right::

1. Containers recap
2. What Kubernetes is for
3. Architecture
4. The declarative model

*— break —*

5. Core workloads
6. Networking
7. Config & secrets
8. `kubectl`

*— break —*

9. **Hands-on:** deploy a 2-tier app on a local cluster
10. The pain of raw YAML
11. Bridge to Lesson 2

---
layout: section
---

# Part 1
## Containers recap

≈ 15 minutes

---

# Why containerize at all

The deployment problem before containers:

<v-clicks>

- "Works on my machine" — different libc, different Java, different Python.
- Heavy isolation = a full VM per service.
- Light isolation = `chroot` or shared host, fragile.
- Reproducibility was tribal knowledge: shell scripts, Ansible, Chef.

</v-clicks>

<v-click>

A container packages a process **with its filesystem and dependencies**, runs it in a sandbox, and ships the bundle as one artifact.

</v-click>

---

# Container vs VM

```
┌──────────────────────────┐   ┌──────────────────────────┐
│         VM               │   │       Container          │
├──────────────────────────┤   ├──────────────────────────┤
│  App                     │   │  App                     │
│  Libs                    │   │  Libs                    │
│  Guest OS (kernel + FS)  │   │       —— shares host ——  │
│  Hypervisor              │   │  Container runtime       │
│  Host OS                 │   │  Host OS (one kernel)    │
│  Hardware                │   │  Hardware                │
└──────────────────────────┘   └──────────────────────────┘
```

- VM: own kernel · seconds to minutes to boot · hundreds of MB to GB.
- Container: shares the kernel · milliseconds to start · tens of MB.

A container is **a process with restricted views of the system**, not a tiny machine.

---

# What a Linux container really is

Three kernel primitives, glued together:

<v-clicks>

- **Namespaces** — give the process a private view: PID, network, mount, user, UTS, IPC, cgroup.
- **Cgroups** — limit and account: CPU shares, memory ceiling, IO weight.
- **Union filesystems** (overlayfs) — stack read-only image layers + a writable layer on top.

</v-clicks>

<v-click>

No magic. `unshare`, `mount`, `cgroup`, `exec`. A container runtime is the code that calls these in the right order.

</v-click>

---

# OCI: images, runtimes, distribution

OCI = Open Container Initiative. Three specs:

| Spec | What it standardises |
|------|----------------------|
| **Image** | Layout of a container image (layers + manifest + config) |
| **Runtime** | How to run a container from a filesystem bundle |
| **Distribution** | Registry HTTP API (push/pull) |

<br>

A Docker image, a Buildah image, a Podman image — same OCI bytes. Kubernetes only sees OCI.

---

# Runtimes you'll meet

<div class="grid grid-cols-2 gap-6">

<div>

**Low-level**
- `runc` — reference OCI runtime
- `crun` — same, in C, faster start
- `kata-containers` — lightweight VM per container

</div>

<div>

**High-level**
- `containerd` — what Docker uses; what most K8s clusters use
- `CRI-O` — built for Kubernetes
- `Docker engine` — historically *the* runtime; removed from K8s since 1.24

</div>

</div>

<br>

Kubernetes talks to the high-level runtime over **CRI** (Container Runtime Interface). The high-level runtime calls the low-level one.

---

# What containers alone don't give you

You have one binary in one image. Now:

<v-clicks>

- You need 30 copies for capacity → who decides which machine each runs on?
- One copy crashes → who restarts it?
- A pod's IP changes on restart → how do clients find it?
- You push a new version → how do you roll out without downtime?
- Two services need different secrets → where do those come from?
- A node dies → how do its workloads migrate?

</v-clicks>

<v-click>

That list is the problem statement for Kubernetes.

</v-click>

---
layout: section
---

# Part 2
## What Kubernetes is for

≈ 10 minutes

---

# The N-machines problem

Without an orchestrator, deploying containers across many machines means inventing all of these yourself:

| Concern | What you'd build |
|---------|------------------|
| Scheduling | Decide which machine runs what |
| Health | Detect crashes, restart |
| Service discovery | Tell client "instance B's address" |
| Load balancing | Spread traffic across replicas |
| Rollouts | New version, no downtime, rollback on failure |
| Config / secrets | Inject per-environment values |
| Storage | Move volumes when pods move |
| Networking | Cross-host pod-to-pod connectivity |

Kubernetes is the open-source answer to all of those.

---

# A short history

<v-clicks>

- **2003** — Google Borg, internal cluster manager.
- **2013** — Docker makes containers mainstream.
- **2014** — Google open-sources Kubernetes, distilled from Borg lessons.
- **2015** — CNCF founded; K8s donated.
- **2017–18** — Swarm, Mesos, DC/OS fade; Kubernetes wins.

</v-clicks>

<v-click>

It won because of two bets: a **declarative API** and a **plugin-everything** model (CNI, CSI, CRI, admission). Both will reappear all course long.

</v-click>

---

# What Kubernetes is, in one line

> A platform that runs a **declarative control loop** over a cluster of machines, exposing a **uniform API** for everything you'd want to do to "compute things".

<br>

- *Declarative*: you describe end-state, not steps.
- *Control loop*: the platform keeps reality matching the description.
- *Uniform API*: every resource — pods, secrets, volumes, your custom CRDs in Lesson 5 — speaks the same protocol.

---

# What K8s is NOT

<v-clicks>

- Not a PaaS. It runs your containers; it does not build them.
- Not a CI/CD system. It's the deploy target.
- Not opinionated about your app structure. Microservices, monoliths — both fit.
- Not magic for stateful workloads. Databases on K8s are doable, but not free.
- Not a security boundary by default. Namespaces are *not* tenancy.

</v-clicks>

---
layout: section
---

# Part 3
## Architecture

≈ 25 minutes

---

# A cluster in one diagram

```mermaid
flowchart LR
  subgraph CP[Control plane]
    API[kube-apiserver]
    ETCD[(etcd)]
    SCH[scheduler]
    CM[controller-manager]
  end
  subgraph N1[Node]
    K1[kubelet]
    P1[kube-proxy]
    R1[containerd]
  end
  subgraph N2[Node]
    K2[kubelet]
    P2[kube-proxy]
    R2[containerd]
  end
  USER[kubectl] --> API
  API <--> ETCD
  SCH --> API
  CM --> API
  K1 --> API
  K2 --> API
```

Two halves: a **control plane** that thinks, and **nodes** that run your containers.

---

# kube-apiserver

The **only** component that talks to etcd. Everything else talks to the API server.

<v-clicks>

- REST over HTTPS.
- Authentication, authorisation (RBAC), admission control.
- Versioned resources (`apps/v1`, `v1`, …).
- **Watch protocol** — long-lived streams of changes, the basis of every controller.

</v-clicks>

<v-click>

If the API server is up, the cluster works. If it's down, *running* pods keep running, but nothing new happens.

</v-click>

---

# etcd

A consistent, distributed key-value store. The single source of truth.

<v-clicks>

- Raft consensus → quorum-based writes → losing a node is fine, losing a majority is not.
- Stores every resource as JSON/proto.
- Don't touch directly. Always go through the API server.
- Back it up. Always.

</v-clicks>

---

# The scheduler

One job: **pick a node for every pending Pod**.

<v-clicks>

- **Filtering** — drop nodes that don't fit (no resources, wrong arch, taint mismatch).
- **Scoring** — rank the survivors (spread, affinity, packing).
- **Binding** — write `pod.spec.nodeName` via the API server.

</v-clicks>

<v-click>

That's it. After binding, the scheduler is done. *Running* the pod is the kubelet's problem.

</v-click>

---

# Controller manager

A single process running **many** small controllers. Each one has the same shape:

```text
loop:
  observe(api)             # what does the API say should exist?
  diff(actual, desired)
  act()                    # create / update / delete to close the gap
  update_status()
```

<v-clicks>

- Deployment controller — makes ReplicaSets.
- ReplicaSet controller — makes Pods.
- Node controller — marks dead nodes NotReady.
- ServiceAccount controller — creates default SAs.
- … dozens more.

</v-clicks>

<v-click>

Lesson 6 builds one of these from scratch.

</v-click>

---

# The node

```
┌─────────────────────────────────────────┐
│                kubelet                  │
│  (the pod-supervisor on this node)      │
├─────────────────────────────────────────┤
│   CRI → containerd → runc → your app    │
├─────────────────────────────────────────┤
│   CNI plugin (pod networking)           │
│   kube-proxy (Service routing)          │
└─────────────────────────────────────────┘
```

<v-clicks>

- **kubelet** — polls the API server for pods assigned to this node, makes them so.
- **kube-proxy** — programs iptables/IPVS so Service IPs route to pod IPs.
- **CNI plugin** — gives each pod an IP and connects pod networks across nodes.
- **CRI runtime** — actually starts and stops containers.

</v-clicks>

---

# Anatomy of a request

```mermaid
sequenceDiagram
  participant U as kubectl apply
  participant API as kube-apiserver
  participant ETCD as etcd
  participant CM as Deployment ctrl
  participant SCH as scheduler
  participant K as kubelet
  U->>API: POST Deployment
  API->>ETCD: persist
  CM->>API: watch Deployments
  CM->>API: create ReplicaSet, then Pods (Pending)
  SCH->>API: watch pending pods
  SCH->>API: bind pod to node N
  K->>API: watch pods on N
  K->>K: pull image, run container
  K->>API: status → Running
```

No component pushes work to another. Everyone **watches** the API server and **reacts**. That's the model.

---

# Pluggability

Kubernetes ships interfaces, not implementations:

| Interface | What plugs in | Examples |
|-----------|---------------|----------|
| **CRI** | Container runtimes | containerd, CRI-O |
| **CNI** | Pod networking | Cilium, Calico, Flannel |
| **CSI** | Storage | AWS EBS, Ceph, OpenEBS |
| **Device plugins** | GPUs, FPGAs | NVIDIA, Intel |
| **Admission webhooks** | Policy | Kyverno, OPA Gatekeeper |
| **CRDs + controllers** | Anything else | your operators (Lesson 5–6) |

This is why Kubernetes won — and why "Kubernetes" means something slightly different in every shop.

---
layout: section
---

# Part 4
## The declarative model

≈ 20 minutes · the single most important idea today

---

# Imperative vs declarative

<div class="grid grid-cols-2 gap-6">

<div>

### Imperative

```bash
docker run -d nginx:1.25
docker run -d nginx:1.25
docker run -d nginx:1.25
# one of them just crashed.
# does the system notice?
# does it restart? when?
```

You issue commands. The system forgets.

</div>

<div>

### Declarative

```yaml
kind: Deployment
spec:
  replicas: 3
  template:
    spec:
      containers:
      - image: nginx:1.25
```

You describe the end-state. The system remembers it forever and works to reach it.

</div>

</div>

---

# Desired vs actual state

Every Kubernetes resource has these two views:

<v-clicks>

- `spec` — **desired state**, written by you.
- `status` — **actual state**, written by controllers.

</v-clicks>

<v-click>

A controller's job is to make `status` match `spec`. Forever.

</v-click>

<v-click>

```yaml
spec:
  replicas: 3       # I want three
status:
  readyReplicas: 2  # right now two are healthy
```

Something **will** happen, because the two disagree.

</v-click>

---

# The reconciliation loop

```text
forever:
    desired = api.get(resource).spec
    actual  = world.observe(resource)
    if desired == actual:
        wait for next event
    else:
        try to close the gap
        update status
```

<v-clicks>

- This is what every built-in controller is.
- This is what your operator will be in Lesson 6.
- Same shape for built-in resources and your own CRDs.

</v-clicks>

---

# Level-triggered, not edge-triggered

<div class="grid grid-cols-2 gap-6">

<div>

### Edge-triggered

"Pod crashed" event fires once.
Miss it → you've missed it forever.

</div>

<div>

### Level-triggered

The desired state still says "3 replicas".
You can reconcile any time and converge.

</div>

</div>

<br>

<v-click>

Kubernetes is **level-triggered**. Controllers can crash, restart, fall behind, miss events — and converge anyway because they re-read the world every loop.

</v-click>

<v-click>

Operator pitfall #1 (we'll see it again in Lesson 6): writing controllers that depend on "having seen the event". Don't.

</v-click>

---

# Idempotency

A controller may reconcile the same resource a thousand times in a minute.

<v-clicks>

- Each pass must be safe to repeat.
- "Create if missing, update if exists" — never "create" blindly.
- Side effects keyed on resource identity, not invocation count.

</v-clicks>

<v-click>

The reward: **self-healing is a free consequence of the model**. Kill a pod, the ReplicaSet controller sees `desired=3, actual=2`, creates one. You did nothing.

</v-click>

---
layout: center
class: text-center
---

# Break

10 minutes.

When we come back: what you'll actually deploy.

---
layout: section
---

# Part 5
## Core workloads

≈ 30 minutes

---

# The Pod

The atomic unit. **A pod is one or more containers that share a network namespace and (optionally) volumes.**

<v-clicks>

- One IP per pod. All containers in it share that IP and `localhost`.
- Usually one app container + zero or more sidecars (proxy, logger, init).
- Pods are **mortal**. They have no stable identity. Don't get attached.

</v-clicks>

<v-click>

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: hello
spec:
  containers:
  - name: app
    image: nginx:1.25
    ports: [{ containerPort: 80 }]
```

You will almost never write a raw Pod. Higher-level workloads create Pods for you.

</v-click>

---

# Why never just a Pod

A raw pod is a one-shot. If it dies, no one resurrects it.

<v-clicks>

- The **node** dies → the pod is gone.
- You delete it → it's gone.
- The pod crashes → the restart policy lives in the *kubelet on that node*; works only while the node is alive.

</v-clicks>

<v-click>

You want a **controller** to keep replacing it. Enter ReplicaSet, Deployment, StatefulSet, DaemonSet.

</v-click>

---

# ReplicaSet

A controller whose job is: **keep N pods matching this label selector alive**.

<v-clicks>

- You rarely create one directly.
- A Deployment makes a ReplicaSet *per version*.
- Kill a pod, it makes a new one to hit `replicas: N`.

</v-clicks>

<v-click>

```yaml
kind: ReplicaSet
spec:
  replicas: 3
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      containers: [ ... ]
```

</v-click>

---

# Deployment

The workload you'll write 90% of the time for stateless apps.

<v-clicks>

- Wraps ReplicaSets.
- Supports **rolling updates**: launch new pods, retire old ones, control surge & unavailable.
- Keeps **revision history** — rollback is `kubectl rollout undo`.

</v-clicks>

<v-click>

```yaml
kind: Deployment
spec:
  replicas: 3
  strategy:
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  template:
    spec:
      containers:
      - image: myapp:v1.4.2
```

Change the image, K8s does the choreography.

</v-click>

---

# Deployment, annotated

```yaml {all|3|5|6-7|8-9|10-13|14-22|all}
apiVersion: apps/v1
kind: Deployment
metadata: { name: web, namespace: demo }
spec:
  replicas: 3
  selector:                            # how the Deployment finds its pods
    matchLabels: { app: web }
  strategy:                            # how to roll new versions out
    type: RollingUpdate
  template:                            # the Pod template the RS will instantiate
    metadata:
      labels: { app: web }             # MUST match selector above
    spec:
      containers:
      - name: web
        image: nginx:1.25
        ports: [{ containerPort: 80 }]
        resources:
          requests: { cpu: 50m, memory: 64Mi }
          limits:   { cpu: 200m, memory: 128Mi }
        readinessProbe:
          httpGet: { path: /, port: 80 }
```

---

# StatefulSet

For workloads that need **stable identity** and **stable storage**.

<v-clicks>

- Pods are named `web-0`, `web-1`, `web-2` — predictable, not random.
- Each pod gets its **own** PersistentVolumeClaim.
- Started, scaled, terminated in order.

</v-clicks>

<v-click>

Use for: databases, Kafka, etcd, anything where "instance 0 means something".

</v-click>

<v-click>

Don't use it because "my app has state". Most apps just need a Deployment + a managed DB.

</v-click>

---

# DaemonSet

**One pod per node.** As nodes come and go, the DaemonSet keeps up.

<v-clicks>

- Log shippers (Fluent Bit, Vector).
- Node-level monitoring (node-exporter).
- CNI agents, kube-proxy itself on managed K8s.

</v-clicks>

---

# Job and CronJob

<div class="grid grid-cols-2 gap-6">

<div>

### Job

Run pods until **N successes**, then stop.

```yaml
kind: Job
spec:
  completions: 1
  parallelism: 1
  template:
    spec:
      restartPolicy: OnFailure
      containers:
      - image: migrate:v1
        command: ["./migrate"]
```

</div>

<div>

### CronJob

Schedule Jobs on a cron expression.

```yaml
kind: CronJob
spec:
  schedule: "0 2 * * *"
  jobTemplate:
    spec:
      template: ...
```

Nightly backups, reports, cleanups.

</div>

</div>

---

# Which workload, when?

| Workload | Use when |
|----------|---------|
| **Deployment** | Stateless service, interchangeable replicas |
| **StatefulSet** | Each replica has identity (DB, Kafka) and persistent disk |
| **DaemonSet** | Logically belongs to a node (logging, metrics, CNI) |
| **Job** | Runs to completion (migrations, batch) |
| **CronJob** | Scheduled Job |
| *(rare) raw Pod* | Debug session, one-off `kubectl run` |

Pick the lowest-level abstraction that still owns the lifecycle for you.

---
layout: section
---

# Part 6
## Networking

≈ 25 minutes

---

# Four problems

Kubernetes networking solves four distinct concerns:

<v-clicks>

1. **Pod-to-pod** across nodes — every pod reachable from every other pod.
2. **Pod-to-Service** — stable address for a moving set of pods.
3. **External-to-Service** — clients outside the cluster reaching pods inside.
4. **Pod-to-external** — pods reaching the wider internet.

</v-clicks>

<v-click>

We'll cover the first three in depth. The fourth is "normal egress, plus NetworkPolicies" — mentioned only.

</v-click>

---

# Pod IPs

Two rules, enforced by the CNI plugin:

<v-clicks>

- **Every pod gets its own IP.** No NAT between pods on the same cluster.
- **Pod IPs change on every restart.** Don't hard-code them anywhere.

</v-clicks>

<v-click>

The implementation varies (overlay, BGP, eBPF). You don't write the CNI plugin — you pick one when the cluster is built.

</v-click>

<v-click>

What you care about: pod-to-pod just works, and pod IPs are ephemeral.

</v-click>

---

# Service: the stable address

If pod IPs change, how does a frontend find a backend?

<v-clicks>

- You don't talk to pods directly.
- You talk to a **Service** — a virtual IP + DNS name owned by the cluster.
- The Service routes traffic to a set of pods chosen by **label selector**.

</v-clicks>

<v-click>

```yaml
apiVersion: v1
kind: Service
metadata: { name: api, namespace: demo }
spec:
  selector: { app: api }       # any pod with this label is a backend
  ports:
  - port: 80
    targetPort: 8080
```

</v-click>

<v-click>

DNS name inside the cluster: `api.demo.svc.cluster.local` — or `api.demo` from another namespace, `api` from the same one.

</v-click>

---

# Service types

| Type | What it exposes | Use for |
|------|-----------------|---------|
| `ClusterIP` *(default)* | Virtual IP, in-cluster only | Service-to-service |
| `NodePort` | Same + a port on every node | Bare metal, debugging |
| `LoadBalancer` | Same + a cloud LB | Public services on managed K8s |
| `ExternalName` | DNS CNAME to an external host | "Wrap" an external dependency |

<v-click>

A **headless** Service (`clusterIP: None`) skips the virtual IP and just publishes pod IPs in DNS. StatefulSets use this so clients can address `web-0.web` directly.

</v-click>

---

# Endpoints (or EndpointSlices)

<v-clicks>

- A Service has a *selector*.
- A controller watches pods, finds those matching the selector, and writes their IPs into **EndpointSlices**.
- `kube-proxy` reads EndpointSlices and programs iptables/IPVS so traffic to the Service IP load-balances to those pod IPs.

</v-clicks>

<v-click>

You almost never edit Endpoints by hand. But knowing they exist is how you debug *"Service has no endpoints"*.

</v-click>

---

# Ingress

A Service can publish a TCP/UDP port. **Ingress** does HTTP(S) routing on top.

<v-clicks>

- Routes by hostname, path, header.
- Terminates TLS.
- One Ingress per app; one Ingress *controller* per cluster.

</v-clicks>

<v-click>

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata: { name: web }
spec:
  ingressClassName: nginx
  rules:
  - host: app.example.com
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service: { name: web, port: { number: 80 } }
```

</v-click>

<v-click>

You need an Ingress controller installed (nginx, Traefik, HAProxy, Envoy-based). The Ingress object alone does nothing.

</v-click>

---

# The Gateway API

A successor to Ingress, role-separated:

<v-clicks>

- **GatewayClass** — what kind of gateway (managed by infra team).
- **Gateway** — instance of one (platform team).
- **HTTPRoute / TCPRoute / GRPCRoute** — routing rules (app team).

</v-clicks>

<v-click>

GA since 2023. New work should start here. Existing Ingress isn't going away.

</v-click>

---

# NetworkPolicies (for awareness)

Default: **every pod can talk to every other pod**. That's usually too open.

<v-clicks>

- A `NetworkPolicy` allow-lists flows by label selector.
- Implemented by the CNI (Cilium, Calico, etc.).
- Without a supporting CNI, NetworkPolicies are silently no-ops.

</v-clicks>

<v-click>

We won't use them in today's lab. Mentioned so you know they exist when a security review asks.

</v-click>

---
layout: section
---

# Part 7
## Config & secrets

≈ 10 minutes

---

# ConfigMap

Non-secret key-value config, decoupled from the image.

```yaml
apiVersion: v1
kind: ConfigMap
metadata: { name: app-config }
data:
  LOG_LEVEL: info
  feature-x.json: |
    { "enabled": true, "rate": 0.5 }
```

<v-clicks>

- Inject as env vars or mount as files.
- Changes don't auto-restart pods — you have to roll the Deployment.
- Don't put secrets here. RBAC doesn't distinguish ConfigMaps from secrets the same way.

</v-clicks>

---

# Secret

Same shape as ConfigMap, base64-encoded, treated specially.

```yaml
apiVersion: v1
kind: Secret
metadata: { name: db }
type: Opaque
stringData:
  password: hunter2
```

<v-clicks>

- "Encrypted" only if you enable etcd encryption at rest. Default is base64 — that's encoding, not encryption.
- RBAC on `secrets` should be tight.
- Better options exist (External Secrets Operator, Vault) — covered in Lesson 4.

</v-clicks>

---

# How pods consume them

<div class="grid grid-cols-2 gap-6">

<div>

### As env vars

```yaml
spec:
  containers:
  - name: app
    envFrom:
    - configMapRef: { name: app-config }
    - secretRef:    { name: db }
```

</div>

<div>

### As files

```yaml
spec:
  containers:
  - name: app
    volumeMounts:
    - { name: cfg, mountPath: /etc/app }
  volumes:
  - name: cfg
    configMap: { name: app-config }
```

</div>

</div>

<v-click>

Files update in place when the ConfigMap changes (eventually). Env vars are baked at pod start — you must restart the pod.

</v-click>

---

# Namespaces

Logical partition of cluster objects.

<v-clicks>

- A name lives in one namespace. Two `Service`s named `api` can coexist in `dev` and `prod`.
- Most resources are namespaced (Pod, Deployment, Service, …).
- Some are cluster-wide (Node, PersistentVolume, ClusterRole, CRDs).
- RBAC, ResourceQuotas, LimitRanges, NetworkPolicies bind to namespaces.

</v-clicks>

<v-click>

A namespace is **not a security boundary** by itself. A pod in `dev` can still reach a Service in `prod` unless a NetworkPolicy forbids it.

</v-click>

---
layout: section
---

# Part 8
## `kubectl` essentials

≈ 15 minutes

---

# kubeconfig

`~/.kube/config` — a list of:

<v-clicks>

- **Clusters** — API server URLs + CAs.
- **Users** — credentials (token, client cert, OIDC).
- **Contexts** — `(cluster, user, default namespace)` tuples.

</v-clicks>

<v-click>

```bash
kubectl config get-contexts
kubectl config use-context kind-demo
kubectl config set-context --current --namespace=demo
```

</v-click>

---

# The verbs

```bash
kubectl get pods                        # list
kubectl get pod web-abc -o yaml         # one, full

kubectl describe pod web-abc            # human view + events
kubectl logs web-abc -c app -f          # follow logs
kubectl exec -it web-abc -- sh          # shell inside

kubectl apply -f manifest.yaml          # declarative create/update
kubectl delete -f manifest.yaml         # remove

kubectl port-forward svc/web 8080:80    # local port → cluster service
kubectl explain pod.spec.containers     # what fields exist?
```

These ten cover ≥ 90% of your day.

---

# `apply` vs `create` vs `replace`

<v-clicks>

- `kubectl create` — error if it already exists. Imperative.
- `kubectl replace -f` — error if it doesn't exist; overwrites entirely.
- `kubectl apply -f` — create-or-update, **merges your YAML with what's on the server** using last-applied annotations / server-side apply.

</v-clicks>

<v-click>

Stick with `apply` for everything declarative. Reach for the imperatives only at the shell prompt for debugging.

</v-click>

---

# Useful when you're stuck

```bash
kubectl get pods -A                            # everything, every namespace
kubectl get events --sort-by=.lastTimestamp    # what just happened?
kubectl rollout status deploy/web              # is the rollout done?
kubectl rollout undo   deploy/web              # roll back
kubectl debug -it pod/web --image=busybox      # debug container alongside
kubectl get pod web -o jsonpath='{.spec.nodeName}'
```

<v-click>

Two habits that pay off:

- Use `-o yaml` to learn the schema by reading the real thing.
- Use `kubectl explain` instead of Googling.

</v-click>

---
layout: center
class: text-center
---

# Break

10 minutes.

When we come back: hands keyboard, real cluster.

---
layout: section
---

# Part 9
## Hands-on

≈ 60 minutes

---

# What we'll build

```mermaid
flowchart LR
  U[browser]
  IC[Ingress<br/>nginx]
  S1[Service: web]
  D1[Deployment: web<br/>3 replicas]
  S2[Service: postgres<br/>headless]
  ST[StatefulSet: postgres<br/>1 replica + PVC]
  CM[ConfigMap]
  SE[Secret]
  U --> IC --> S1 --> D1
  D1 -.reads.-> CM
  D1 -.reads.-> SE
  D1 --> S2 --> ST
```

A 2-tier app: an nginx-based frontend talking to a Postgres backend, exposed through an Ingress on `localhost`.

---

# Prereqs

You need three binaries on your laptop:

<v-clicks>

- **Docker** (or Podman with `KIND_EXPERIMENTAL_PROVIDER=podman`)
- **kind** — Kubernetes-in-Docker, our local cluster.
- **kubectl**

</v-clicks>

<v-click>

```bash
kind version
kubectl version --client
docker info
```

All materials are in `demo/`.

</v-click>

---

# The lab, in steps

<v-clicks>

1. `kind create cluster --config demo/kind.yaml`
2. Install ingress-nginx:<br/>`kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml`
3. `kubectl wait -n ingress-nginx --for=condition=ready pod -l app.kubernetes.io/component=controller --timeout=120s`
4. `kubectl apply -f demo/00-namespace.yaml`
5. `kubectl apply -f demo/10-config.yaml`
6. `kubectl apply -f demo/20-postgres.yaml`
7. `kubectl apply -f demo/30-web.yaml`
8. `kubectl apply -f demo/40-ingress.yaml`
9. `kubectl -n demo get all`
10. Open `http://localhost/` — Ingress maps to port 80 via the kind config.

</v-clicks>

---

# Once it's up, break it

<v-clicks>

- `kubectl -n demo delete pod -l app=web` — watch the Deployment heal.
- `kubectl -n demo scale deploy/web --replicas=5` — watch new pods schedule.
- Change `image:` in `demo/30-web.yaml`, `apply` again — watch a rolling update.
- `kubectl -n demo rollout undo deploy/web` — roll back.
- `kubectl -n demo exec -it postgres-0 -- psql -U app -d appdb` — poke the DB.
- `kubectl -n demo describe pod postgres-0` — read the events.

</v-clicks>

<v-click>

Leave this lab convinced that every `kubectl apply` is a **change to desired state**, never a *command to do something now*.

</v-click>

---

# Where the YAML hurts

Open `demo/30-web.yaml`. Count:

<v-clicks>

- How many places does `app: web` appear? (selector, template labels, Service selector…)
- How would you ship this to a second environment with different replica counts?
- How would you parametrise the image tag from your CI?
- How would you bundle the 5-file app as one **release** you could roll back atomically?

</v-clicks>

<v-click>

These four questions are why Helm exists.

</v-click>

---
layout: section
---

# Wrap-up

---

# What you should be able to do in the afternoon

<v-clicks>

- Read a Kubernetes manifest and predict what will happen when it's applied.
- Pick the right workload type for a new service.
- Reach for `kubectl describe` and `kubectl get events` before Googling.
- Recognise that *everything* in K8s is a control loop over `spec` and `status`.

</v-clicks>

---

# Where this falls short

You have a 2-tier app deployed. What's missing for real life?

<v-clicks>

- Same app for `dev` / `staging` / `prod` — without copy-pasting five files three times.
- Versioned releases with a "give me v1.4.2 of this app" semantics.
- Atomic rollback of *the whole release*, not one Deployment.
- A way to declare "this app needs Postgres" without writing Postgres yourself.
- Sharing app definitions across teams or companies.

</v-clicks>

---
layout: center
class: text-center
---

# Next: Helm

Lesson 2 — Helm Fundamentals.

Same lab, packaged differently. You'll feel the difference within fifteen minutes.
