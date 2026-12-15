{{- define "pleme-lib.workload.metadata.v1" -}}
metadata:
  name: {{ include "pleme-lib.fullname" . }}
  namespace: {{ include "pleme-lib.namespace" . }}
  labels:
    {{- include "pleme-lib.labels" . | nindent 4 }}
  {{- $resAnnotations := include "pleme-lib.resourceAnnotations" . }}
  {{- if $resAnnotations }}
  annotations:
    {{- $resAnnotations | nindent 4 }}
  {{- end }}
{{- end -}}

{{- define "pleme-lib.workload.validate.v1" -}}
{{- include "pleme-lib.compliance.validate" . -}}
{{- include "pleme-lib.compliance.storage.posture.validate" . -}}
{{- include "pleme-lib.wasm-component.validate" . -}}
{{- end -}}

{{- define "pleme-lib.workload.default.v1" -}}
{{- $v := index .ctx.Values .key -}}
{{- if kindIs "invalid" $v -}}
{{- index (include "pleme-lib.defaults.v1" .ctx | fromJson) .key -}}
{{- else -}}
{{- $v -}}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.workload.restartPolicy.v1" -}}
{{- $p := include "pleme-lib.workload.default.v1" (dict "ctx" . "key" "restartPolicy") -}}
{{- if not (has $p (list "OnFailure" "Never")) -}}
{{- fail (printf "restartPolicy must be OnFailure or Never for a Job or CronJob pod, got %q" $p) -}}
{{- end -}}
{{- $p -}}
{{- end -}}

{{- define "pleme-lib.workload.podTemplate.v1" -}}
{{- $kind := .kind -}}
{{- $serving := has $kind (list "Deployment" "DaemonSet") -}}
{{- with .ctx -}}
metadata:
  labels:
    {{- include "pleme-lib.selectorLabels" . | nindent 4 }}
    app: {{ include "pleme-lib.fullname" . }}
    {{- $cl := include "pleme-lib.compliance.labels" . | trim }}
    {{- if $cl }}
    {{- $cl | nindent 4 }}
    {{- end }}
  {{- /* Emitted only when something is in it. Every helper can render
         empty, and an `annotations:` key with no entries is YAML null:
         a typed decoder refuses the whole Deployment for it (engenho's
         typed_decode gate flagged pleme-llama-server, 2026-09-28). */ -}}
  {{- $runtimeAnnotations := include "pleme-lib.wasm-component.annotations" (dict "ctx" . "extraEgress" list) }}
  {{- $podAnnotations := trim (printf "%s\n%s\n%s\n%s\n%s\n%s"
        $runtimeAnnotations
        (include "pleme-lib.prometheusAnnotations" .)
        (include "pleme-lib.istioAnnotations" .)
        (include "pleme-lib.compliance.annotations" .)
        (include "pleme-lib.compliance.audit.annotations" .)
        (.Values.podAnnotations | default dict | toYaml | trimAll "{}" )) }}
  {{- if $podAnnotations }}
  annotations:
    {{- include "pleme-lib.prometheusAnnotations" . | nindent 4 }}
    {{- include "pleme-lib.istioAnnotations" . | nindent 4 }}
    {{- include "pleme-lib.compliance.annotations" . | nindent 4 }}
    {{- include "pleme-lib.compliance.audit.annotations" . | nindent 4 }}
    {{- with $runtimeAnnotations }}
    {{- . | nindent 4 }}
    {{- end }}
    {{- with .Values.podAnnotations }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- end }}
spec:
  {{- with include "pleme-lib.runtimeclass" . }}
  {{- . | nindent 2 }}
  {{- end }}
  serviceAccountName: {{ include "pleme-lib.serviceAccountName" . }}
  automountServiceAccountToken: {{ include "pleme-lib.compliance.automountServiceAccountToken" . }}
  {{- $airgapSecrets := include "pleme-lib.compliance.airgap.imagePullSecrets" . | trim }}
  {{- if or .Values.imagePullSecrets $airgapSecrets }}
  imagePullSecrets:
    {{- with .Values.imagePullSecrets }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
    {{- if $airgapSecrets }}
    {{- $airgapSecrets | nindent 4 }}
    {{- end }}
  {{- end }}
  securityContext:
    {{- include "pleme-lib.podSecurityContext" . | nindent 4 }}
  {{- if or (.Values.preflight).enabled (.Values.shinkaWait).enabled (gt (len (.Values.initContainers | default list)) 0) }}
  initContainers:
    {{- include "pleme-lib.preflightInitContainer" . | nindent 4 }}
    {{- include "pleme-lib.shinkaWaitInitContainer" . | nindent 4 }}
    {{- with .Values.initContainers }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- end }}
  {{- if not $serving }}
  restartPolicy: {{ include "pleme-lib.workload.restartPolicy.v1" . }}
  {{- end }}
  containers:
    - name: {{ include "pleme-lib.name" . }}
      {{- with include "pleme-lib.wasm-component.image" . }}
      image: {{ . }}
      {{- else }}
      image: {{ include "pleme-lib.compliance.image" . }}
      imagePullPolicy: {{ include "pleme-lib.compliance.image.pullPolicy" . }}
      {{- end }}
      {{- with .Values.command }}
      command:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with .Values.args }}
      args:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with .Values.ports }}
      ports:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- /* pleme-lib 0.9.0+: pod env contributions come from each
            applied overlay's `podEnv` surface (e.g. fips overlay
            injects FIPS-mode env vars). Aggregated via dispatch. */ -}}
      {{- $overlayEnv := include "pleme-lib.overlay.dispatchAll" (list "podEnv" .) | trim }}
      {{- $telemetryEnv := include "pleme-lib.telemetry-export" . | trim }}
      {{- $protocolEnv := include "pleme-lib.protocol.env.v1" . | trim }}
      {{- if or (or (.Values.downwardApi).enabled (gt (len (.Values.env | default list)) 0)) $overlayEnv $telemetryEnv $protocolEnv }}
      env:
        {{- if (.Values.downwardApi).enabled }}
        - name: POD_NAME
          valueFrom:
            fieldRef:
              fieldPath: metadata.name
        - name: POD_NAMESPACE
          valueFrom:
            fieldRef:
              fieldPath: metadata.namespace
        - name: NODE_NAME
          valueFrom:
            fieldRef:
              fieldPath: spec.nodeName
        {{- end }}
        {{- if $overlayEnv }}
        {{- $overlayEnv | nindent 8 }}
        {{- end }}
        {{- if $telemetryEnv }}
        {{- $telemetryEnv | nindent 8 }}
        {{- end }}
        {{- if $protocolEnv }}
        {{- $protocolEnv | nindent 8 }}
        {{- end }}
        {{- with .Values.env }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      {{- end }}
      {{- with .Values.envFrom }}
      envFrom:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with .Values.resources }}
      resources:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      securityContext:
        {{- include "pleme-lib.containerSecurityContext" . | nindent 8 }}
      {{- if and $serving (ne (toString (.Values.health).enabled) "false") }}
      {{- if (.Values.health).battery }}
      {{- include "pleme-lib.service-battery-probes" . | nindent 6 }}
      {{- else }}
      livenessProbe:
        {{- with (.Values.health).livenessProbe }}
        {{- toYaml . | nindent 8 }}
        {{- else }}
        {{- include "pleme-lib.livenessProbe" . | nindent 8 }}
        {{- end }}
      readinessProbe:
        {{- with (.Values.health).readinessProbe }}
        {{- toYaml . | nindent 8 }}
        {{- else }}
        {{- include "pleme-lib.readinessProbe" . | nindent 8 }}
        {{- end }}
      {{- if (.Values.startupProbe).enabled }}
      startupProbe:
        {{- include "pleme-lib.startupProbe" . | nindent 8 }}
      {{- end }}
      {{- end }}
      {{- end }}
      {{- with (concat (.Values.volumeMounts | default list) (include "pleme-lib.access-volumes.mounts" . | fromYamlArray) (include "pleme-lib.secret-ref.mounts" . | fromYamlArray)) }}
      volumeMounts:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with .Values.lifecycle }}
      lifecycle:
        {{- toYaml . | nindent 8 }}
      {{- end }}
    {{- range .Values.sidecars }}
    - {{- toYaml . | nindent 6 }}
    {{- end }}
  {{- with (concat (.Values.volumes | default list) (include "pleme-lib.access-volumes" . | fromYamlArray) (include "pleme-lib.secret-ref.volumes" . | fromYamlArray)) }}
  volumes:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  terminationGracePeriodSeconds: {{ .Values.terminationGracePeriodSeconds | default 30 }}
  {{- with .Values.priorityClassName }}
  priorityClassName: {{ . }}
  {{- end }}
  {{- $availReq := include "pleme-lib.compliance.availability.required" . }}
  {{- if or .Values.topologySpreadConstraints (eq $availReq "true") }}
  topologySpreadConstraints:
  {{- if eq $availReq "true" }}
  {{- include "pleme-lib.compliance.availability.topologySpread" . | nindent 4 }}
  {{- else }}
    {{- toYaml .Values.topologySpreadConstraints | nindent 4 }}
  {{- end }}
  {{- end }}
  {{- $sched := .Values.global | default dict }}
  {{- with (.Values.nodeSelector | default $sched.nodeSelector) }}
  nodeSelector:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with (.Values.tolerations | default $sched.tolerations) }}
  tolerations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with .Values.affinity }}
  affinity:
    {{- toYaml . | nindent 4 }}
  {{- end }}
{{- end -}}
{{- end -}}


{{- define "pleme-lib.job.spec.v1" -}}
{{- $kind := .kind -}}
{{- with .ctx -}}
{{- with .Values.activeDeadlineSeconds -}}
activeDeadlineSeconds: {{ . }}
{{ end -}}
backoffLimit: {{ include "pleme-lib.workload.default.v1" (dict "ctx" . "key" "backoffLimit") }}
{{- with .Values.completions }}
completions: {{ . }}
{{- end }}
{{- with .Values.parallelism }}
parallelism: {{ . }}
{{- end }}
{{- if not (kindIs "invalid" .Values.ttlSecondsAfterFinished) }}
ttlSecondsAfterFinished: {{ .Values.ttlSecondsAfterFinished }}
{{- end }}
template:
  {{- include "pleme-lib.workload.podTemplate.v1" (dict "ctx" . "kind" $kind) | nindent 2 }}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.job.v1" -}}
{{- include "pleme-lib.workload.validate.v1" . -}}
apiVersion: batch/v1
kind: Job
{{ include "pleme-lib.workload.metadata.v1" . }}
spec:
  {{- include "pleme-lib.job.spec.v1" (dict "ctx" . "kind" "Job") | nindent 2 }}
{{- end -}}

{{- define "pleme-lib.cronjob.v1" -}}
{{- include "pleme-lib.workload.validate.v1" . -}}
{{- if not .Values.schedule -}}
{{- fail "schedule is required: a CronJob runs on a clock and has no default one" -}}
{{- end -}}
{{- $policy := include "pleme-lib.workload.default.v1" (dict "ctx" . "key" "concurrencyPolicy") -}}
{{- if not (has $policy (list "Allow" "Forbid" "Replace")) -}}
{{- fail (printf "concurrencyPolicy must be Allow, Forbid or Replace, got %q" $policy) -}}
{{- end -}}
apiVersion: batch/v1
kind: CronJob
{{ include "pleme-lib.workload.metadata.v1" . }}
spec:
  schedule: {{ .Values.schedule | quote }}
  {{- with .Values.timeZone }}
  timeZone: {{ . | quote }}
  {{- end }}
  concurrencyPolicy: {{ $policy }}
  {{- if not (kindIs "invalid" .Values.suspend) }}
  suspend: {{ .Values.suspend }}
  {{- end }}
  {{- with .Values.startingDeadlineSeconds }}
  startingDeadlineSeconds: {{ . }}
  {{- end }}
  successfulJobsHistoryLimit: {{ include "pleme-lib.workload.default.v1" (dict "ctx" . "key" "successfulJobsHistoryLimit") }}
  failedJobsHistoryLimit: {{ include "pleme-lib.workload.default.v1" (dict "ctx" . "key" "failedJobsHistoryLimit") }}
  jobTemplate:
    spec:
      {{- include "pleme-lib.job.spec.v1" (dict "ctx" . "kind" "CronJob") | nindent 6 }}
{{- end -}}

{{- define "pleme-lib.daemonset.v1" -}}
{{- include "pleme-lib.workload.validate.v1" . -}}
apiVersion: apps/v1
kind: DaemonSet
{{ include "pleme-lib.workload.metadata.v1" . }}
spec:
  selector:
    matchLabels:
      {{- include "pleme-lib.selectorLabels" . | nindent 6 }}
  {{- with .Values.updateStrategy }}
  updateStrategy:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  template:
    {{- include "pleme-lib.workload.podTemplate.v1" (dict "ctx" . "kind" "DaemonSet") | nindent 4 }}
{{- end -}}
