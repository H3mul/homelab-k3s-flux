{{- $new := semverCompare ">= 1.14.0-0" (default .TalosVersion .Node.RuntimeData.TalosVersion) -}}
{{- if $new }}
apiVersion: v1alpha1
kind: KubeletConfig
extraArgs:
  feature-gates: GracefulNodeShutdown=true
config:
  serverTLSBootstrap: true
  cpuManagerPolicy: none
---
apiVersion: v1alpha1
kind: ResolverConfig
nameservers:
  - address: 1.1.1.1
  - address: 8.8.8.8
---
{{- end }}
machine:
{{- if not $new }}
  kubelet:
    extraArgs:
      feature-gates: GracefulNodeShutdown=true
    extraConfig:
      serverTLSBootstrap: true
      cpuManagerPolicy: none
{{- end }}
  network:
{{- if not $new }}
    nameservers:
      - 1.1.1.1
      - 8.8.8.8
{{- end }}
    interfaces:
      - interface: eno1
        dhcp: true
  sysctls:
    fs.inotify.max_user_watches: "1048576"
    fs.inotify.max_user_instances: "8192"
{{- if .Data.gvisor }}
    # gVisor needs unprivileged user namespaces; this overrides the Talos (KSPP) default
    user.max_user_namespaces: "11255"
{{- end }}
  time:
    disabled: false
  logging:
    destinations:
      - endpoint: tcp://vector.hemul.net:5171
        format: json_lines
