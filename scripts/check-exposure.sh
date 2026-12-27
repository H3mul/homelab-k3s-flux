#!/usr/bin/env bash
# Lists which Gateway serves each hostname, and fails if
#   - a route has more than one parent, or a hostname is on two Gateways
#   - a host on the Gateway `tunnel` answers without the Cloudflare Access login
# Usage: check-exposure.sh [routes.json]   (default: the live routes, from kubectl)
# Asks each tunnel host for / only, so an Access exception for a single path is not seen.
set -euo pipefail

# Hosts that are public on purpose, separated by spaces
PUBLIC=""

if [[ $# -gt 0 ]]; then routes=$(<"$1"); else routes=$(kubectl get httproute -A -o json); fi

# "<hostname> <gateway>" for every host
hosts=$(jq -r '.items[] | .spec as $s | ($s.hostnames // [])[] | "\(.) \($s.parentRefs[]?.name)"' <<<"$routes" | sort -u)
[[ -n $hosts ]] || { echo "no routes found" >&2; exit 1; }
column -t <<<"$hosts"

failed=0
fail() { echo "FAIL: $*" >&2; failed=1; }

while read -r route; do
  [[ -z $route ]] || fail "$route has more than one parent"
done < <(jq -r '.items[] | select((.spec.parentRefs | length) > 1) | "\(.metadata.namespace)/\(.metadata.name)"' <<<"$routes")

while read -r host; do
  [[ -z $host ]] || fail "$host is on more than one Gateway"
done < <(cut -d' ' -f1 <<<"$hosts" | uniq -d)

while read -r host; do
  [[ -n $host && " $PUBLIC " != *" $host "* ]] || continue
  answer=$(curl -s -o /dev/null -m 15 -w '%{http_code} %{redirect_url}' "https://$host/") || true
  [[ $answer =~ ^302\ https://[a-z0-9-]+\.cloudflareaccess\.com/ ]] || fail "$host does not show the Access login: $answer"
done < <(awk '$2 == "tunnel" {print $1}' <<<"$hosts")

[[ $failed -eq 0 ]] && echo "OK"
exit $failed
