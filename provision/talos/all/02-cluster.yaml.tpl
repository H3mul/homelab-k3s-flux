{{- /* Talos 1.14 splits the cluster section into documents (legacy fields conflict with them), so each setting has two forms.
       Drop the else branches once every node runs 1.14. */ -}}
{{- $new := semverCompare ">= 1.14.0-0" (default .TalosVersion .Node.RuntimeData.TalosVersion) -}}
{{- if $new }}
# schedulable control planes (allowSchedulingOnMasters)
apiVersion: v1alpha1
kind: KubeNodeConfig
taints:
  node-role.kubernetes.io/control-plane:
    $patch: delete
---
# CNI none: Cilium is applied by provision/bootstrap.sh and then kept by Flux (cluster/cilium)
apiVersion: v1alpha1
kind: KubeFlannelCNIConfig
$patch: delete
---
# kube-proxy off: Cilium replaces it
apiVersion: v1alpha1
kind: KubeProxyConfig
enabled: false
---
apiVersion: v1alpha1
kind: KubeControllerManagerConfig
extraArgs:
  bind-address: 0.0.0.0
---
apiVersion: v1alpha1
kind: KubeSchedulerConfig
extraArgs:
  bind-address: 0.0.0.0
---
# heap profiles at /debug/pprof (cluster admins only)
apiVersion: v1alpha1
kind: KubeAPIServerConfig
extraArgs:
  profiling: "true"
---
# Talos 1.14 generates workloadIsolation: true. democratic-csi finds the host's iscsid with pgrep + nsenter,
# which the isolated PID namespace should hide, so iSCSI volumes could no longer attach.
apiVersion: v1alpha1
kind: SecurityProfileConfig
$patch: delete
{{- else }}
cluster:
  allowSchedulingOnControlPlanes: true
  network:
    cni:
      name: none   # Cilium is applied by provision/bootstrap.sh and then kept by Flux (cluster/cilium)
  proxy:
    disabled: true
  controllerManager:
    extraArgs:
      bind-address: 0.0.0.0
  scheduler:
    extraArgs:
      bind-address: 0.0.0.0
{{- if semverCompare ">= 1.14.0-0" .TalosVersion }}
  # the 1.14 base config no longer carries the endpoint SAN, a node still on 1.13 needs it until it upgrades
  apiServer:
    certSANs:
      - homelab.hemul.net
{{- end }}
{{- end }}
---
machine:
  certSANs:
    - homelab.hemul.net
{{- if $new }}
---
apiVersion: v1alpha1
kind: ResolverConfig
searchDomains:
  disableDefault: true
{{- else }}
  network:
    disableSearchDomain: true
{{- end }}
