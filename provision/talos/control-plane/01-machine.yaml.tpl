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
machine:
  network:
    interfaces:
      - interface: eno1
        dhcp: true
  sysctls:
    fs.inotify.max_user_watches: "1048576"
    fs.inotify.max_user_instances: "8192"
    # gVisor needs unprivileged user namespaces; this overrides the Talos (KSPP) default
    user.max_user_namespaces: "11255"
  time:
    disabled: false
  logging:
    destinations:
      - endpoint: tcp://vector.hemul.net:5171
        format: json_lines
