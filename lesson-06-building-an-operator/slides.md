---
theme: seriph
title: Building an Operator
info: Lesson 6 of 6 — Helm & Operators
class: text-center
highlighter: shiki
transition: slide-left
mdc: true
---

# Lesson 6
## Building an Operator

Kubebuilder · controller-runtime · Go

---
layout: two-cols
---

# Agenda

::left::

1. Picking your flavor
2. Scaffolding with Kubebuilder
3. The `Reconcile` loop
4. Watches & owner references
5. Finalizers

::right::

6. Status & conditions
7. Webhooks
8. RBAC
9. Testing with envtest
10. Packaging & OLM
11. **Hands-on:** `WebApp` operator E2E

---
layout: section
---

# 1 · Picking your flavor

Go (Kubebuilder/Operator SDK) · Helm-based · Ansible-based — trade-offs

---
layout: section
---

# 2 · Scaffolding

```bash
kubebuilder init --domain example.com --repo example.com/webapp-operator
kubebuilder create api --group apps --version v1alpha1 --kind WebApp
```

What got generated, and why each file exists.

---
layout: section
---

# 3 · The Reconcile loop

```go
func (r *WebAppReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error)
```

Idempotent · returns `Result{}` or requeues · error semantics

---
layout: section
---

# 4 · Watches & owner references

`SetupWithManager` · `Owns()` vs `Watches()` · garbage collection via `ownerReferences`

---
layout: section
---

# 5 · Finalizers

Pre-delete cleanup · the `DeletionTimestamp` dance · don't leak external state

---
layout: section
---

# 6 · Status & conditions

The status subresource · conventional `Conditions []metav1.Condition` · `ObservedGeneration`

---
layout: section
---

# 7 · Webhooks

Defaulting · validation · conversion · cert management

---
layout: section
---

# 8 · RBAC

`+kubebuilder:rbac` markers · least privilege · generated `ClusterRole`

---
layout: section
---

# 9 · Testing

`envtest` · `controller-runtime` testing utilities · table-driven reconcile tests

---
layout: section
---

# 10 · Packaging

`make bundle` · channels · publishing to OperatorHub

---
layout: center
---

# Hands-on

Build a `WebApp` operator end-to-end:
CRD → Deployment + Service + Ingress, with status, validation webhook, and a finalizer.

Materials in `demo/`.

---
layout: center
---

# Course wrap-up

You can now: read & write charts, deliver them through GitOps, and extend Kubernetes with a custom controller in Go.
