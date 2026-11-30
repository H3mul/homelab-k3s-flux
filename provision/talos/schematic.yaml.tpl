{{- /* Talos 1.14 moved install.extraKernelArgs out of the machine config: they belong in the schematic. */ -}}
customization:
{{- if semverCompare ">= 1.14.0-0" .TalosVersion }}
  extraKernelArgs:
    - intel_iommu=igfx_off
    - talos.logging.kernel=tcp://vector.hemul.net:5170
{{- end }}
  systemExtensions:
    officialExtensions:
      - siderolabs/intel-ucode
      - siderolabs/iscsi-tools
{{- if .Data.gvisor }}
      - siderolabs/gvisor   # runtime class gvisor (runsc) for the terracotta-army workspace
{{- end }}
