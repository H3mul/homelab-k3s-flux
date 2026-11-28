#!/bin/sh
# From-scratch provisioning of a Talos cluster: Talos config and etcd bootstrap with TOPF, then the CNI.
# Needs nodes booted into Talos maintenance mode (PXE), topf, kubectl, sops with the PGP key.
#
# Cilium comes from provision/kustomizations/cni, the same kustomization whose values.yaml the Flux
# HelmRelease (cluster/cilium) reads, so the provisioned CNI and the Flux-managed one cannot drift apart.
# Not for a running cluster: use `topf apply` / `topf upgrade` in provision/talos for those.
set -eu

[ "${1:-}" = "--from-scratch" ] || { echo "usage: $0 --from-scratch   (wipes nothing, but bootstraps etcd: fresh nodes only)" >&2; exit 1; }

cd "$(dirname "$0")/talos"

# Nodes stay NotReady until a CNI exists, so skip topf's readiness waits.
topf apply --auto-bootstrap --skip-post-apply-checks

KUBECONFIG="$(mktemp)"; export KUBECONFIG
trap 'rm -f "$KUBECONFIG"' EXIT
topf kubeconfig > "$KUBECONFIG"

kubectl kustomize --enable-helm ../kustomizations | kubectl apply -f -
kubectl wait --for=condition=Ready nodes --all --timeout=10m

echo "Cluster is up. Next: merge talosconfig (topf talosconfig), then bootstrap Flux (README, section 2)."
