{{- define "factory.ociImage" -}}
{{- $i := .image -}}
{{- $i.repository }}{{ with $i.tag }}:{{ . }}{{ end }}{{ with $i.digest }}@{{ . }}{{ end }}
{{- end }}

{{- define "factory.ociContainer" -}}
{{- $o := .program.oci -}}
- name: {{ .name }}
  image: {{ include "factory.ociImage" $o }}
  {{- with $o.command }}
  command:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $o.args }}
  args:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with .env }}
  env:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $o.config }}
  {{- if or .configMap .secret }}
  envFrom:
    {{- with .configMap }}
    - configMapRef:
        name: {{ . }}
    {{- end }}
    {{- with .secret }}
    - secretRef:
        name: {{ . }}
    {{- end }}
  {{- end }}
  {{- end }}
  {{- with $o.ports }}
  ports:
    {{- range . }}
    - name: {{ .name }}
      containerPort: {{ .containerPort }}
    {{- end }}
  {{- end }}
  {{- with $o.livenessProbe }}
  livenessProbe:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $o.readinessProbe }}
  readinessProbe:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with .program.resources }}
  resources:
    {{- toYaml . | nindent 4 }}
  {{- end }}
{{- end }}

{{- define "factory.oci" -}}
{{- $p := .program -}}
{{- if not $p.oci }}
{{- fail (printf "programs.%s.oci.image is required under placement.runtime kubernetes-oci" .name) }}
{{- end }}
{{- if $p.schedule }}
apiVersion: batch/v1
kind: CronJob
metadata:
  name: {{ .name }}
  namespace: {{ .namespace }}
  labels:
    app.kubernetes.io/name: {{ .name }}
spec:
  schedule: {{ $p.schedule | quote }}
  concurrencyPolicy: Forbid
  successfulJobsHistoryLimit: 1
  failedJobsHistoryLimit: 3
  jobTemplate:
    spec:
      backoffLimit: 2
      template:
        metadata:
          labels:
            app.kubernetes.io/name: {{ .name }}
        spec:
          restartPolicy: OnFailure
          automountServiceAccountToken: false
          containers:
            {{- include "factory.ociContainer" . | nindent 12 }}
{{- else }}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ .name }}
  namespace: {{ .namespace }}
  labels:
    app.kubernetes.io/name: {{ .name }}
spec:
  replicas: 1
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app.kubernetes.io/name: {{ .name }}
  template:
    metadata:
      labels:
        app.kubernetes.io/name: {{ .name }}
    spec:
      automountServiceAccountToken: false
      containers:
        {{- include "factory.ociContainer" . | nindent 8 }}
{{- end }}
{{- end }}
