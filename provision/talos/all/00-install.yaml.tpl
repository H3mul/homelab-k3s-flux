{{- /* Install disk: UnattendedInstallConfig from Talos 1.14 (mutually exclusive with machine.install), machine.install before. */ -}}
{{- $wwid := get .Node.Data "wwid" -}}
{{- $bus := get .Node.Data "busPath" -}}
{{- $sel := "" -}}
{{- if $wwid }}{{ $sel = printf "disk.wwid == %q" $wwid }}{{ end -}}
{{- if $bus }}{{ $sel = printf "disk.bus_path == %q" $bus }}{{ end -}}
{{- if semverCompare ">= 1.14.0-0" (default .TalosVersion .Node.RuntimeData.TalosVersion) }}
apiVersion: v1alpha1
kind: UnattendedInstallConfig
provisioning:
  diskSelector:
    match: {{ $sel }}
  wipe: false
{{- else }}
machine:
  install:
    diskSelector:
{{- if $wwid }}
      wwid: {{ $wwid }}
{{- end }}
{{- if $bus }}
      busPath: {{ $bus }}
{{- end }}
    extraKernelArgs:
      - intel_iommu=igfx_off
      - talos.logging.kernel=tcp://vector.hemul.net:5170
{{- end }}
