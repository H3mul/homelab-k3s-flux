# Talos K8 Cluster FluxCD Repository

Based on the guide in

https://geek-cookbook.funkypenguin.co.nz/kubernetes/

## Install local administration tools

```
yay -S kubectl kubeseal flux-bin talosctl topf sops go-task
```

## 1. Install Talos
https://www.talos.dev/v1.3/introduction/getting-started/

The cluster is defined with [TOPF](https://github.com/postfinance/topf) in `provision/talos`:
`topf.yaml` (nodes, versions), patch files in `all/`, `control-plane/` and `node/<host>/`, `schematic.yaml.tpl`
(system extensions), and `secrets.yaml` (the Talos secrets bundle, SOPS-encrypted with the PGP key).

Requires nodes to be booted to Talos maintenance mode - PXE is the easiest way

```bash
# Config, etcd bootstrap and the CNI (Cilium) in one go; fresh nodes only. See the script for what it runs.
./provision/bootstrap.sh --from-scratch

cd provision/talos
topf talosconfig > talosconfig && talosctl config merge ./talosconfig && rm talosconfig
```

Look at what would be generated or changed at any time, nothing is written to the nodes:

```bash
topf render -o /tmp/render      # per-node machine configs, plain files
topf apply --dry-run            # diff against the live nodes; exit code 2 when there is one
```

Cilium is provisioned from `provision/kustomizations/cni`, the same kustomization whose `values.yaml` the Flux
HelmRelease (`cluster/cilium`) reads, so the two stay in step.

Additionally, each node needs to be

- Added to the endpoint dns (see `clusterEndpoint` in `provision/talos/topf.yaml`)
- Added to the router as a BGP neighbor peer group: https://cloud.redhat.com/blog/metallb-in-bgp-mode

### Upgrading Talos and Kubernetes

> [!IMPORTANT]
> Talos usually cannot jump over major versions 
> 
> look for logs like:
> ```
> Error: pre-flight checks failed: host version 1.7.6 is too old to upgrade to Talos 1.9.4
>```
> [#10447](https://github.com/siderolabs/talos/discussions/10447)

If your version is too old for a direct upgrade, progressively jump major talos versions with corresponding kubernetes versions until latest. Wait for all services to be healthy before proceeding.

Update the desired talos and kubernetes versions in `provision/talos/topf.yaml`. A new Talos version or extension
changes the schematic: register it with the image factory once (`topf schematic-ids --submit-to-factory`; this sends
the schematic, extension names and kernel args, to factory.talos.dev).

Upgrade Talos, one node at a time (control-plane nodes are always sequential):

```
cd provision/talos
topf upgrade --dry-run                          # which nodes would change
topf apply --dry-run                            # config diff first
topf apply --nodes-filter '^mimir$'             # confirms each diff
topf upgrade --nodes-filter '^mimir$'           # drains, upgrades, reboots, uncordons; add --stage to reboot yourself
topf apply --dry-run                            # again: Talos defaults follow the version the node now runs; review, then apply
```

## 2. Bootstrap flux:
https://fluxcd.io/flux/installation/#github-and-github-enterprise

Set up a github personal access token and run:

(to regenerate token, first delete the current flux secret: `kubectl -n flux-system delete secret flux-system`)

```bash
GITHUB_TOKEN=personal-access-token \
flux bootstrap github \
  --owner=H3mul \
  --repository=homelab-k3s-flux \
  --personal \
  --path bootstrap
```

## Upgrading Flux

https://github.com/fluxcd/flux2/discussions/5572

```
flux migrate -v 2.7 -f .
git commit -am "Migrate to Flux v2.7 APIs"
git push
flux reconcile source git flux-system 

# Wait for reconciliation

flux migrate
```

## 3. Deploy Sealed-Secret keys

https://github.com/bitnami-labs/sealed-secrets

https://geek-cookbook.funkypenguin.co.nz/kubernetes/sealed-secrets/

The sealed secrets in this repo will fail to decrypt until the keys are delivered to the controller

```bash
# Deploy all sealed-secrets keys from SOPS:
sops -d sealed-secrets.sops.yaml | kubectl apply -f -

# Restart the controller to pick up the new secrets
kubectl rollout restart -n sealed-secrets deployment sealed-secrets
```

> [!IMPORTANT]
> Sealed-secrets automatically rolls the encryption keys. The old keys are kept in the kube namespace, and are required to decrypt old secrets.

The latest keys should be used to make new sealed secrets. Kubeseal can fetch it automatically, provided it is pointed at the correct namespace:

```bash
# Seal a new secret with the latest key
kubeseal --controller-name=sealed-secrets --controller-namespace=sealed-secrets -o yaml < input.yaml > sealed-output.yaml

# Reencrypt an old secret with the latest key
kubeseal --re-encrypt --controller-name=sealed-secrets --controller-namespace=sealed-secrets -o yaml < old-sealed-secret.yaml > sealed-secret.yaml

# Verify that a secret can be decrypted by one of the keys stored in the kube namespace
kubeseal --validate --controller-name=sealed-secrets --controller-namespace=sealed-secrets < sealed-secret.yaml
```

It is also possible to do most operations locally, provided the keys are fetched and up to date:

```bash
# Fetch the latest public key for new secret sealing:
kubeseal --fetch-cert --controller-name=sealed-secrets --controller-namespace=sealed-secrets > sealed-secrets.pem

# Fetch all stored secrets and store them using SOPS
kubectl -n sealed-secrets get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml --sort-by=.metadata.creationTimestamp | \
  sops -e --input-type yaml --output-type yaml --encrypted-regex '^(data|stringData)$' /dev/stdin > sealed-secrets.sops.yaml

git commit -am "Update sealed secret backups"
```

```bash
# Seal a new secret using the stored public key
kubeseal --cert sealed-secrets.pem < input.yaml > sealed-output.yaml

# Decrypt a secret locally with the latest private key
kubeseal --recovery-unseal --recovery-private-key <(sops -d sealed-secrets.sops.yaml | yq -r '.items[-1].data["tls.key"] | @base64d') < sealed-secret-file.yaml
```

All these commands and more are in [`.taskfiles/kubeseal.yaml`](.taskfiles/kubeseal.yaml) for convenience with Taskfile

## Shared login

Apps behind Authelia (`auth.hemul.net`) ask for one shared login. Its users are in one sealed secret, so anyone can make their own login or change their password, without a key and without telling anybody the password:

```bash
scripts/authelia-user.sh <name>   # needs openssl, kubectl and kubeseal, but no access to the cluster
git commit -am "Update login of <name>"   # one changed line; then open a pull request
```

It works a few minutes after the merge, without a restart. To remove a user, delete their line in [`sealed-secret-authelia-users.yaml`](cluster/authelia/sealed-secret-authelia-users.yaml); administrators are on the list `$admins` in the same file.

To put an app behind the login, copy `cluster/syncthing/securitypolicy-syncthing.yaml`, and add a rule for its host in `cluster/authelia/helmrelease-authelia.yaml` and its namespace in `cluster/authelia/referencegrant-authelia.yaml`.

## Troubleshoot

### Annual Cluster Certificate Expiration

If a cluster remains up for over a year, the access cert may expire before auto renewal. Diagnose with `talosctl config info`, which will have a line like "Certificate expires: ..."

To manually refresh the talos cert (and kube cert), run:

```bash
cd provision/talos

# New talosctl client config from the secrets committed in SOPS (needs SOPS decryption access)
topf talosconfig > talosconfig && talosctl config merge ./talosconfig && rm talosconfig

# Pull a kube config with fresh certs (topf mints a 12h admin kubeconfig on demand; nothing long-lived to expire)
topf kubeconfig > kubeconfig && export KUBECONFIG=$PWD/kubeconfig   # git-ignored below; or merge it yourself

# Verify new expiration date
talosctl config info

# Test kube access
kubectl get nodes -o wide
```

### Generate new Sealed-Secret keys

If the original keys are lost, they can be regenerated:
https://github.com/bitnami-labs/sealed-secrets/blob/main/docs/bring-your-own-certificates.md

Commit the new public key to `sealed-secrets.pem` in this repo and reseal all the sealedsecrets
