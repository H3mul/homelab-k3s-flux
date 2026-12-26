#!/usr/bin/env bash
# List CRDs without a live Flux owner (HelmRelease or Kustomization), tab separated: verdict, owner, objects, crd
#   unused   the owner is gone and none of its CRDs has objects; the only verdict crds-purge deletes
#   in-use   the owner is gone, but it still has objects, or they couldn't be counted
#   moved    a HelmRelease/Kustomization with the owner's name lives in another namespace
#   unknown  no owner recorded, e.g. created by an operator (Cilium); check by hand
set -euo pipefail

names='[.items[].metadata | "\(.namespace)/\(.name)"] | if length == 0 then error("no Flux objects found, refusing to guess") else . end'
hr=$(kubectl get helmreleases.helm.toolkit.fluxcd.io -A -o json | jq -c "$names")
ks=$(kubectl get kustomizations.kustomize.toolkit.fluxcd.io -A -o json | jq -c "$names")

orphans=$(kubectl get crd -o json | jq -r --argjson hr "$hr" --argjson ks "$ks" '
  .items[].metadata
  | (.labels // {}) as $l | (.annotations // {}) as $a
  | (if   $l["helm.toolkit.fluxcd.io/name"]      then [$hr, $l["helm.toolkit.fluxcd.io/namespace"], $l["helm.toolkit.fluxcd.io/name"]]
     elif $a["meta.helm.sh/release-name"]        then [$hr, $a["meta.helm.sh/release-namespace"], $a["meta.helm.sh/release-name"]]
     elif $l["kustomize.toolkit.fluxcd.io/name"] then [$ks, $l["kustomize.toolkit.fluxcd.io/namespace"], $l["kustomize.toolkit.fluxcd.io/name"]]
     else null end) as $o
  | if $o == null then "unknown\t-\t\(.name)"
    elif ($o[0] | index("\($o[1])/\($o[2])")) then empty
    elif ($o[0] | any(endswith("/\($o[2])"))) then "moved\t\($o[1])/\($o[2])\t\(.name)"
    else "gone\t\($o[1])/\($o[2])\t\(.name)" end')
[ -n "$orphans" ] || exit 0

count() { # prints ? when the objects can't be listed
  local n
  if n=$(kubectl get "$3" -A -o name 2>/dev/null); then n=$(grep -c . <<<"$n" || true); else n='?'; fi
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$n" "$3"
}
export -f count

xargs -P 8 -L 1 bash -c 'count "$@"' _ <<<"$orphans" | awk -F'\t' -v OFS='\t' '
  { row[NR] = $0; if ($3 != "0") busy[$2] = 1 }
  END { for (i = 1; i <= NR; i++) { $0 = row[i]; if ($1 == "gone") $1 = ($2 in busy) ? "in-use" : "unused"; print } }' | sort
