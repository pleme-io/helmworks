{{/*
pleme-lib: deployment named template

Produces a standard Deployment for pleme-io services.

When `.Values.compliance.baseline` is set, the deployment is rendered with
baseline-driven hardening (seccomp, automount, image-digest, topology spread,
audit annotations) and validated at template time — non-compliant values
fail with an explicit error.
*/}}

{{- define "pleme-lib.deployment" -}}
{{- include "pleme-lib.workload.validate.v1" . -}}
apiVersion: apps/v1
kind: Deployment
{{ include "pleme-lib.workload.metadata.v1" . }}
spec:
  {{- $rests := and (.Values.scaleToZero).enabled (not ((.Values.scaleToZero).target).name) }}
  {{- if not (or (.Values.autoscaling).enabled $rests) }}
  {{- /* `default` treats 0 as empty and would silently force replicas
        back to 1 — an explicit nil-check is required so `replicaCount: 0`
        (scale-to-zero) survives. */ -}}
  {{- if kindIs "invalid" .Values.replicaCount }}
  replicas: 1
  {{- else }}
  replicas: {{ .Values.replicaCount }}
  {{- end }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "pleme-lib.selectorLabels" . | nindent 6 }}
  {{- with .Values.strategy }}
  strategy:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  template:
    {{- include "pleme-lib.workload.podTemplate.v1" (dict "ctx" . "kind" "Deployment") | nindent 4 }}
{{- end }}
