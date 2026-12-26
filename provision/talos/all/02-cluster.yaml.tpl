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
---
machine:
  certSANs:
    - homelab.hemul.net
---
apiVersion: v1alpha1
kind: ResolverConfig
searchDomains:
  disableDefault: true
