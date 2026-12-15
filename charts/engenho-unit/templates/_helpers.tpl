{{/* The workload's name: `name`, or the release name. */}}
{{- define "engenho-unit.name" -}}
{{- default .Release.Name .Values.name | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
engenho-unit.daemonset: one unit run as an engenho workload, from a dict
{name, namespace, unit, package, user, group, slice, resources, env}. The chart's
own DaemonSet and every program of an umbrella chart render through it, so the
workload has one shape. slice, resources and env (a container env list) are optional: absent, the object
is the one the chart rendered before they existed.
*/}}
{{- define "engenho-unit.daemonset" -}}
apiVersion: apps/v1
kind: DaemonSet
metadata:
  name: {{ .name }}
  namespace: {{ .namespace }}
  labels:
    app.kubernetes.io/name: {{ .name }}
spec:
  selector:
    matchLabels:
      app.kubernetes.io/name: {{ .name }}
  template:
    metadata:
      annotations:
        kakoi.pleme.io/root: "unit-run starts as root to become the unit's own account"
        {{- with .slice }}
        engenho.pleme.io/slice: {{ . | quote }}
        {{- end }}
      labels:
        app.kubernetes.io/name: {{ .name }}
    spec:
      restartPolicy: Always
      # engenho's native backend refuses the service-account token volume: a
      # host process has no mount namespace, so a volume is honoured only when
      # its host path and mountPath are the same. A unit never calls the
      # apiserver anyway.
      automountServiceAccountToken: false
      containers:
        - name: {{ .name }}
          image: nix:{{ .package }}
          command:
            - {{ .package }}/bin/engenho
            - unit-run
            - --unit
            - {{ .unit }}
            {{- with .user }}
            - --user
            - {{ . }}
            - --group
            - {{ default . $.group }}
            {{- end }}
          {{- with .env }}
          env:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with .resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
{{- end }}

{{/*
engenho-unit.cronjob: one oneshot unit run on a schedule, from a dict
{name, namespace, unit, package, user, group, slice, resources, schedule,
node}. The pod is pinned to the node by spec.nodeName, as a DaemonSet's pod
is, so it needs no scheduler; a run that is still going when the next is due
is not doubled (concurrencyPolicy Forbid).
*/}}
{{- define "engenho-unit.cronjob" -}}
apiVersion: batch/v1
kind: CronJob
metadata:
  name: {{ .name }}
  namespace: {{ .namespace }}
  labels:
    app.kubernetes.io/name: {{ .name }}
spec:
  schedule: {{ .schedule | quote }}
  concurrencyPolicy: Forbid
  successfulJobsHistoryLimit: 1
  failedJobsHistoryLimit: 3
  jobTemplate:
    spec:
      backoffLimit: 2
      template:
        metadata:
          annotations:
            kakoi.pleme.io/root: "unit-run starts as root to become the unit's own account"
            {{- with .slice }}
            engenho.pleme.io/slice: {{ . | quote }}
            {{- end }}
          labels:
            app.kubernetes.io/name: {{ .name }}
        spec:
          restartPolicy: OnFailure
          automountServiceAccountToken: false
          {{- with .node }}
          nodeName: {{ . }}
          {{- end }}
          containers:
            - name: {{ .name }}
              image: nix:{{ .package }}
              command:
                - {{ .package }}/bin/engenho
                - unit-run
                - --unit
                - {{ .unit }}
                {{- with .user }}
                - --user
                - {{ . }}
                - --group
                - {{ default . $.group }}
                {{- end }}
              {{- with .env }}
              env:
                {{- toYaml . | nindent 16 }}
              {{- end }}
              {{- with .resources }}
              resources:
                {{- toYaml . | nindent 16 }}
              {{- end }}
{{- end }}
