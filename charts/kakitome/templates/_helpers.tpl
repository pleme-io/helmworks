{{- define "kakitome.receiveHost" -}}
{{- printf "%s-receive" (include "pleme-lib.fullname" .) -}}
{{- end }}

{{- define "kakitome.labels" -}}
{{ include "pleme-lib.labels" .root }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{- define "kakitome.selectorLabels" -}}
{{ include "pleme-lib.selectorLabels" .root }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{- define "kakitome.image" -}}
{{- $i := index .root.Values.images .component -}}
{{- printf "%s:%s" $i.repository $i.tag -}}
{{- end }}

{{- define "kakitome.validate" -}}
{{- if and .Values.load.enabled (not .Values.verify.config.positive_control) -}}
{{- fail "verify.config.positive_control is required: a verifier that cannot show a planted gap proves nothing by reporting zero" -}}
{{- end -}}
{{- if and .Values.load.enabled (not .Values.load.config.ledger) -}}
{{- fail "load.config.ledger must name the ledger file under /data" -}}
{{- end -}}
{{- end }}
