{{/* The workload's name: `name`, or the release name. */}}
{{- define "engenho-unit.name" -}}
{{- default .Release.Name .Values.name | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
engenho-unit.probe: one question put to the workload on its own host, from a
dict {port, path, everySeconds, failures}. With a path it is an HTTP GET;
without one, whether the port accepts a connection.
*/}}
{{- define "engenho-unit.probe" -}}
{{- if .path -}}
httpGet:
  path: {{ .path | quote }}
  port: {{ .port }}
{{- else -}}
tcpSocket:
  port: {{ .port }}
{{- end }}
periodSeconds: {{ .everySeconds }}
timeoutSeconds: 5
failureThreshold: {{ .failures }}
{{- end }}

{{/*
engenho-unit.daemonset: one unit run as an engenho workload, from a dict
{name, namespace, unit, package, user, group, slice, resources, env, lifecycle}. The chart's
own DaemonSet and every program of an umbrella chart render through it, so the
workload has one shape. slice, resources, env (a container env list) and lifecycle (values.yaml) are optional: absent, the object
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
      {{- $life := default dict .lifecycle }}
      {{- with $life.stopSeconds }}
      terminationGracePeriodSeconds: {{ . }}
      {{- end }}
      {{- if $life.after }}
      initContainers:
        - name: after
          image: nix:{{ required "lifecycle.waiter is required with lifecycle.after" $life.waiter }}
          command:
            - {{ $life.waiter }}/bin/{{ $life.waiterProgram }}
            {{- range $life.after }}
            - {{ . | quote }}
            {{- end }}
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
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with .resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- $first := default $life.alive $life.ready }}
          {{- with $first }}
          startupProbe:
            {{- include "engenho-unit.probe" (dict "port" .port "path" .path "everySeconds" 1 "failures" (default 60 $life.startSeconds)) | nindent 12 }}
          {{- end }}
          {{- with $life.ready }}
          readinessProbe:
            {{- include "engenho-unit.probe" (dict "port" .port "path" .path "everySeconds" 10 "failures" 3) | nindent 12 }}
          {{- end }}
          {{- with $life.alive }}
          livenessProbe:
            {{- include "engenho-unit.probe" (dict "port" .port "path" .path "everySeconds" 10 "failures" 6) | nindent 12 }}
          {{- end }}
{{- end }}

{{/*
engenho-unit.cronjob: one oneshot unit run on a schedule, from a dict
{name, namespace, unit, package, user, group, slice, resources, schedule,
node, deadlineSeconds}. The pod is pinned to the node by spec.nodeName, as a DaemonSet's pod
is, so it needs no scheduler; a run that is still going when the next is due
is not doubled (concurrencyPolicy Forbid). So a run that never ends stops every
run after it: deadlineSeconds ends one that takes longer (activeDeadlineSeconds).
A failed run is a failed pod (restartPolicy Never), so backoffLimit counts it: a
container restarted in its pod is no failure to engenho, and one crashing session
mint restarted 3196 times in 11 days while every later run waited (2026-12-31).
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
      {{- with .deadlineSeconds }}
      activeDeadlineSeconds: {{ int . }}
      {{- end }}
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
          restartPolicy: Never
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
