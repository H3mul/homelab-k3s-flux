#!/usr/bin/env bash
# Adds a user to the shared login, or changes their password. Asks for the password and seals its hash.
# Usage: authelia-user.sh <name>   Then commit cluster/authelia/sealed-secret-authelia-users.yaml
# Needs openssl, kubectl and kubeseal, but no access to the cluster.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
file=${USERS_FILE:-$root/cluster/authelia/sealed-secret-authelia-users.yaml}
cert=${CERT:-$root/sealed-secrets.pem}

name=${1:-}
[[ $name =~ ^[a-z][a-z0-9_]*$ ]] || { echo "usage: $0 <name>   (a-z, 0-9 and _, a letter first)" >&2; exit 1; }

read -rsp "Password for $name: " password; echo >&2
[[ ${#password} -ge 14 ]] || { echo "Use at least 14 characters" >&2; exit 1; }
read -rsp "Again: " again; echo >&2
[[ $password == "$again" ]] || { echo "The passwords differ" >&2; exit 1; }

# Only through pipes, so that neither the password nor its hash shows up in the process list. printf is a builtin
hash=$(printf '%s' "$password" | openssl passwd -6 -stdin -salt "rounds=500000\$$(openssl rand -hex 8)")
[[ $hash == \$6\$rounds=500000\$* ]] || { echo "openssl made no usable hash" >&2; exit 1; }

printf '%s' "$hash" |
  kubectl create secret generic authelia-users --namespace authelia --dry-run=client --from-file="$name=/dev/stdin" -o json |
  kubeseal --cert "$cert" --format yaml --merge-into "$file"
echo "Sealed. Now commit $file"
