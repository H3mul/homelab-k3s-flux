apiVersion: v1
kind: Secret
type: Opaque
metadata:
  name: ${name}
  namespace: ${namespace}
stringData:
  key: value
