{{/*
pangea-operator helpers — delegates to pleme-lib + executor env injection
*/}}

{{- define "pangea-operator.name" -}}
{{- include "pleme-lib.name" . }}
{{- end }}

{{- define "pangea-operator.fullname" -}}
{{- include "pleme-lib.fullname" . }}
{{- end }}

{{/*
Generate executor environment variables from the executor config section.
These are injected into the operator container alongside user-provided env vars.
*/}}
{{- define "pangea-operator.executorEnv" -}}
- name: TOFU_BINARY
  value: {{ .Values.executor.tofu.binary | quote }}
- name: PANGEA_TIMEOUT
  value: {{ .Values.executor.tofu.timeout | quote }}
- name: PACKER_BINARY
  value: {{ .Values.executor.packer.binary | quote }}
- name: PACKER_TIMEOUT
  value: {{ .Values.executor.packer.timeout | quote }}
- name: PANGEA_WORKSPACE_BASE
  value: {{ .Values.executor.workspaceBase | quote }}
- name: COMPILER_ENDPOINT
  value: {{ .Values.compilerEndpoint | quote }}
{{- if .Values.executor.verbose }}
- name: PANGEA_VERBOSE
  value: "true"
{{- end }}
{{- end }}

{{- define "pangea-operator.goCompiler.name" -}}
{{- printf "%s-go-compiler" (include "pangea-operator.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "pangea-operator.goCompiler.selectorLabels" -}}
app.kubernetes.io/name: pangea-go-compiler
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: go-compiler
{{- end }}

{{- define "pangea-operator.goCompiler.labels" -}}
helm.sh/chart: {{ include "pleme-lib.chart" . }}
{{ include "pangea-operator.goCompiler.selectorLabels" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: pangea-operator
{{- end }}

{{- define "pangea-operator.goCompiler.image" -}}
{{- $img := .Values.goCompiler.image }}
{{- if hasPrefix "nix:" $img.repository }}
{{- $img.repository }}
{{- else if $img.digest }}
{{- printf "%s@%s" $img.repository $img.digest }}
{{- else }}
{{- fail "goCompiler.image.digest is required: the go compiler image is pinned by digest (a nix: closure needs none)" }}
{{- end }}
{{- end }}

{{- define "pangea-operator.goCompiler.backendUrl" -}}
{{- $gc := .Values.goCompiler }}
{{- if $gc.backendUrl }}
{{- $gc.backendUrl }}
{{- else }}
{{- printf "http://%s.%s.svc:%d" (include "pangea-operator.goCompiler.name" .) (include "pleme-lib.namespace" .) (int $gc.port) }}
{{- end }}
{{- end }}
{{- define "pangea-operator.api.name" -}}
{{- printf "%s-api" (include "pangea-operator.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- define "pangea-operator.api.selectorLabels" -}}
app.kubernetes.io/name: pangea-operator-api
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: api
{{- end }}
{{- define "pangea-operator.api.labels" -}}
helm.sh/chart: {{ include "pleme-lib.chart" . }}
{{ include "pangea-operator.api.selectorLabels" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: pangea-operator
{{- end }}
{{- define "pangea-operator.api.image" -}}
{{- $img := .Values.api.image }}
{{- if hasPrefix "nix:" $img.repository }}
{{- $img.repository }}
{{- else if $img.digest }}
{{- printf "%s@%s" $img.repository $img.digest }}
{{- else }}
{{- fail "api.image.digest is required: the API's image is pinned by digest (a nix: closure needs none)" }}
{{- end }}
{{- end }}
{{- define "pangea-operator.api.edgeImage" -}}
{{- $img := .Values.api.edge.image }}
{{- if hasPrefix "nix:" $img.repository }}
{{- $img.repository }}
{{- else if $img.digest }}
{{- printf "%s@%s" $img.repository $img.digest }}
{{- else }}
{{- fail "api.edge.image.digest is required: the image in front of the API is pinned by digest (a nix: closure needs none)" }}
{{- end }}
{{- end }}
{{- define "pangea-operator.api.edgeConfig" -}}
{{- $edge := .Values.api.edge -}}
environment: production
server:
  service_name: pangea-operator-edge
  http_port: {{ int .Values.api.port }}
  health_port: {{ int $edge.healthPort }}
  static_dir: /tmp
  no_static: true
  request_timeout_secs: {{ add (int $edge.requestSeconds) (int $edge.answerSeconds) 5 }}
preflight:
  critical_files: []
  verify_react_bundle: false
proxy:
  enabled: true
  routes:
    - path_prefix: /
      service: pangea-operator-api
      upstreams: ["127.0.0.1:{{ int $edge.innerPort }}"]
      timeout_secs: {{ int $edge.answerSeconds }}
      max_request_bytes: {{ int64 $edge.requestBytes }}
      request_body_secs: {{ int $edge.requestSeconds }}
      hold_response_bytes: {{ int64 $edge.holdBytes }}
{{- end }}
