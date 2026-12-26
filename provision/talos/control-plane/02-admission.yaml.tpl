# The generated config enforces PodSecurity (baseline); workloads here run privileged, so drop it.
apiVersion: v1alpha1
kind: KubeAdmissionControlConfig
name: PodSecurity
$patch: delete
