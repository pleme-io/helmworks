{{/*
llama-server's arguments, derived from .Values.model, .Values.server and
.Values.draft, then .Values.extraArgs. Every value is quoted: container args
are strings.
*/}}
{{- define "pleme-llama-server.args" -}}
- "-m"
- {{ .Values.model.path | quote }}
- "--alias"
- {{ .Values.model.alias | quote }}
- "--host"
- {{ .Values.server.host | quote }}
- "--port"
- {{ .Values.server.port | quote }}
- "-c"
- {{ .Values.server.contextSize | quote }}
- "-ngl"
- {{ .Values.server.gpuLayers | quote }}
- "--flash-attn"
- {{ .Values.server.flashAttn | quote }}
- "--cache-type-k"
- {{ .Values.server.cacheTypeK | quote }}
- "--cache-type-v"
- {{ .Values.server.cacheTypeV | quote }}
- "--parallel"
- {{ .Values.server.parallel | quote }}
- "--cache-reuse"
- {{ .Values.server.cacheReuse | quote }}
{{- if .Values.server.jinja }}
- "--jinja"
{{- end }}
{{- if .Values.server.metrics }}
- "--metrics"
{{- end }}
{{- if .Values.server.embedding }}
- "--embedding"
{{- end }}
{{- with .Values.server.pooling }}
- "--pooling"
- {{ . | quote }}
{{- end }}
{{- if .Values.server.reranking }}
- "--reranking"
{{- end }}
{{- if gt (int .Values.server.batchSize) 0 }}
- "--batch-size"
- {{ int .Values.server.batchSize | quote }}
{{- end }}
{{- if gt (int .Values.server.ubatchSize) 0 }}
- "--ubatch-size"
- {{ int .Values.server.ubatchSize | quote }}
{{- end }}
{{- if gt (int .Values.server.sleepIdleSeconds) 0 }}
- "--sleep-idle-seconds"
- {{ int .Values.server.sleepIdleSeconds | quote }}
{{- end }}
{{- if .Values.draft.path }}
- "--model-draft"
- {{ .Values.draft.path | quote }}
{{- end }}
{{- range .Values.extraArgs }}
- {{ . | quote }}
{{- end }}
{{- end -}}

{{/*
The container environment: HOME when set (the native backend clears the
environment), then .Values.env.
*/}}
{{- define "pleme-llama-server.env" -}}
{{- $env := list -}}
{{- if .Values.home -}}
{{- $env = append $env (dict "name" "HOME" "value" .Values.home) -}}
{{- end -}}
{{- range .Values.env -}}
{{- $env = append $env . -}}
{{- end -}}
{{- with .Values.auth.secretName -}}
{{- $env = append $env (dict "name" "LLAMA_API_KEY" "valueFrom" (dict "secretKeyRef" (dict "name" . "key" ($.Values.auth.passwordKey | default "password")))) -}}
{{- end -}}
{{- toYaml $env -}}
{{- end -}}

{{- define "pleme-llama-server.prepare" -}}
{{- $plan := include "pleme-lib.plexo.plan" . | fromJson -}}
{{- $who := include "pleme-lib.fullname" . -}}
{{- if .Values.part -}}
{{- $part := index $plan.parts .Values.part -}}
{{- $who = $part.name -}}
{{- $_ := set .Values.server "host" $plan.host -}}
{{- $_ := set .Values.server "port" (int $part.port) -}}
{{- if $part.auth.secretName -}}{{- $_ := set .Values "auth" $part.auth -}}{{- end -}}
{{- $_ := set .Values "home" (.Values.home | default (include "pleme-lib.plexo.paths" (dict "context" . "name" $who) | fromJson).state) -}}
{{- end -}}
{{- if and .Values.closure (not .Values.image.repository) (or (not .Values.part) (eq $plan.runtime "native")) -}}
{{- $_ := set .Values.image "repository" (printf "nix:%s" (trimPrefix "nix:" .Values.closure)) -}}
{{- end -}}
{{- if not .Values.image.repository -}}
{{- fail (printf "pleme-llama-server: %s needs image.repository, or closure on engenho's native backend" $who) -}}
{{- end -}}
{{- if .Values.part -}}
{{- $env := dict -}}
{{- range .Values.env -}}{{- $_ := set $env .name (ternary .value (omit . "name") (hasKey . "value")) -}}{{- end -}}
{{- include "pleme-lib.plexo.sealed" (dict "who" $who "auth" (printf "global.plexo.%s.auth.secretName" .Values.part) "env" $env "args" .Values.extraArgs "flags" (list "--api-key")) -}}
{{- end -}}
{{- end -}}
