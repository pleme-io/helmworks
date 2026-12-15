{{- define "factory.catalog" -}}
plane:
  - factory-intake-gate
  - factory-intake-source
  - factory-socket
  - factory-socket-session
  - factory-smoke-push
integrations:
  - factory-orchestrate
  - factory-judge
  - factory-announce
  - factory-observe
  - factory-tikkun
  - factory-tikkun-round
  - factory-report
  - factory-regen
ticket-research:
  - factory-research
integration-maintenance:
  - factory-maintain
akeyless-estate:
  - factory-estate
{{- end }}

{{- define "factory.owner" -}}
{{- $owner := "" }}
{{- range $factory, $programs := (include "factory.catalog" . | fromYaml) }}
{{- if has $.program $programs }}{{ $owner = $factory }}{{ end }}
{{- end }}
{{- $owner }}
{{- end }}
