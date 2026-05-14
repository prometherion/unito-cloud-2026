#!/usr/bin/env bash
# Mint a kubeconfig for a Capsule tenant user, using a client cert signed by
# the cluster CA via the CertificateSigningRequest API.
#
# Usage:
#   ./tenant-user-kubeconfig.sh <user> [group]
#
# Writes <user>.kubeconfig in the current directory.

set -euo pipefail

USER_NAME="${1:?usage: $0 <user> [group]}"
GROUP="${2:-capsule.clastix.io}"
OUTPUT="${OUTPUT:-${USER_NAME}.kubeconfig}"

# Portable base64 (no line wrap) across GNU and BSD coreutils.
b64() { openssl base64 -A; }

WORK=$(mktemp -d)
trap "rm -rf $WORK" EXIT

# 1. Generate key + CSR
openssl req -newkey rsa:2048 -nodes \
  -keyout "$WORK/${USER_NAME}.key" \
  -out    "$WORK/${USER_NAME}.csr" \
  -subj   "/CN=${USER_NAME}/O=${GROUP}" >/dev/null 2>&1

# 2. Submit CSR to the cluster
cat <<EOF | kubectl apply -f -
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  name: ${USER_NAME}
spec:
  request: $(b64 < "$WORK/${USER_NAME}.csr")
  signerName: kubernetes.io/kube-apiserver-client
  usages: [client auth]
  expirationSeconds: 86400
EOF

# 3. Approve and wait for the signed cert
kubectl certificate approve "${USER_NAME}" >/dev/null
for _ in $(seq 1 20); do
  CRT=$(kubectl get csr "${USER_NAME}" -o jsonpath='{.status.certificate}' || true)
  [ -n "$CRT" ] && break
  sleep 1
done
[ -n "$CRT" ] || { echo "CSR was never signed" >&2; exit 1; }
echo "$CRT" | base64 -d > "$WORK/${USER_NAME}.crt"

# 4. Assemble kubeconfig from the current context
CONTEXT=$(kubectl config current-context)
CLUSTER=$(kubectl config view -o jsonpath="{.contexts[?(@.name == \"${CONTEXT}\")].context.cluster}")
SERVER=$(kubectl config view -o jsonpath="{.clusters[?(@.name == \"${CLUSTER}\")].cluster.server}")
CA=$(kubectl config view --raw \
  -o jsonpath="{.clusters[?(@.name == \"${CLUSTER}\")].cluster.certificate-authority-data}")

cat > "$OUTPUT" <<EOF
apiVersion: v1
kind: Config
clusters:
- name: ${CLUSTER}
  cluster:
    server: ${SERVER}
    certificate-authority-data: ${CA}
users:
- name: ${USER_NAME}
  user:
    client-certificate-data: $(b64 < "$WORK/${USER_NAME}.crt")
    client-key-data: $(b64 < "$WORK/${USER_NAME}.key")
contexts:
- name: ${USER_NAME}@${CLUSTER}
  context:
    cluster: ${CLUSTER}
    user: ${USER_NAME}
current-context: ${USER_NAME}@${CLUSTER}
EOF

echo "Wrote ${OUTPUT}"
echo "Use:"
echo "  export KUBECONFIG=$PWD/${OUTPUT}"
echo "  kubectl auth whoami"
