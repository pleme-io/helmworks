{{- define "factory.modelFor" -}}
{{- $m := .m }}
{{- $r := .route }}
{{- $chosen := "" }}
{{- if $r.pin }}
{{- $p := index $m.registry $r.pin }}
{{- if not $p }}
{{- fail (printf "models.routes: pin %s names no registry model" $r.pin) }}
{{- end }}
{{- if not (and $p.enabled (index $m.providers $p.provider).enabled) }}
{{- fail (printf "models.routes: pin %s is disabled or its provider %s is" $r.pin $p.provider) }}
{{- end }}
{{- $chosen = $r.pin }}
{{- else }}
{{- range $g := $r.grades }}
{{- range $k := keys $m.registry | sortAlpha }}
{{- $x := index $m.registry $k }}
{{- if and (not $chosen) (eq $x.grade $g) $x.enabled (index $m.providers $x.provider).enabled }}
{{- $chosen = $k }}
{{- end }}
{{- end }}
{{- end }}
{{- if not $chosen }}
{{- fail (printf "models.routes: no enabled model of grade %s for class %s" (join ", " $r.grades) $r.class) }}
{{- end }}
{{- end }}
{{- index $m.registry $chosen | toJson }}
{{- end }}

{{- define "factory.socketRoutes" -}}
{{- $m := .Values.models }}
{{- $out := dict }}
{{- range $r := $m.routes }}
{{- $model := include "factory.modelFor" (dict "m" $m "route" $r) | fromJson }}
{{- if and (not $r.role) (not $r.layer) }}
{{- $_ := set $out $r.class (dict "provider" $model.provider "model" $model.id) }}
{{- end }}
{{- end }}
{{- dict "routes" $out | toJson }}
{{- end }}
