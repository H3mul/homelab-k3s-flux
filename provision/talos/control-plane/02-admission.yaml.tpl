{{- /* The generated config enforces PodSecurity (baseline); workloads here run privileged, so drop it. */ -}}
{{- if semverCompare ">= 1.14.0-0" (default .TalosVersion .Node.RuntimeData.TalosVersion) }}
apiVersion: v1alpha1
kind: KubeAdmissionControlConfig
name: PodSecurity
$patch: delete
{{- else }}
cluster:
  apiServer:
    admissionControl:
      - name: PodSecurity
        $patch: delete
{{- end }}
