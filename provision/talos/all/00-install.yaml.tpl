{{- /* Install disk; differs per node, see topf.yaml. */ -}}
apiVersion: v1alpha1
kind: UnattendedInstallConfig
provisioning:
  diskSelector:
{{- with get .Node.Data "wwid" }}
    match: {{ printf "disk.wwid == %q" . }}
{{- end }}
{{- with get .Node.Data "busPath" }}
    match: {{ printf "disk.bus_path == %q" . }}
{{- end }}
  wipe: false
