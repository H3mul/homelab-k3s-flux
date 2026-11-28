{{- /* Static hostname. From Talos 1.14: HostnameConfig (generated with auto: stable, which conflicts with hostname). */ -}}
{{- if semverCompare ">= 1.14.0-0" (default .TalosVersion .Node.RuntimeData.TalosVersion) }}
apiVersion: v1alpha1
kind: HostnameConfig
auto:
  $patch: delete
hostname: {{ .Node.Host }}
{{- else }}
machine:
  network:
    hostname: {{ .Node.Host }}
{{- end }}
