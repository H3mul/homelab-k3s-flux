customization:
  extraKernelArgs:
    - intel_iommu=igfx_off
    - talos.logging.kernel=tcp://vector.hemul.net:5170
  systemExtensions:
    officialExtensions:
      - siderolabs/intel-ucode
      - siderolabs/iscsi-tools
      - siderolabs/gvisor   # runtime class gvisor (runsc) for the terracotta-army workspace
