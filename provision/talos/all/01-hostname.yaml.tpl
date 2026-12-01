{{- /* Static hostname. The generated base has a HostnameConfig (auto: stable) when the cluster contract (talosVersion) is 1.14+, whatever the node runs now; it conflicts with machine.network.hostname, so patch it instead (nodes from 1.12 understand the document). */ -}}
{{- if semverCompare ">= 1.14.0-0" .TalosVersion }}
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
