{{- define "pleme-carrier.config" -}}
{{- $v := .context.Values -}}
{{- $parts := .plan.parts -}}
{{- $every := int $v.probes.interval -}}
{{- $sources := dict "plexo_carrier_metrics" (dict "type" "static_metrics" "namespace" "plexo" "metrics" (list (dict "name" "carrier" "kind" "absolute" "value" (dict "gauge" (dict "value" 1.0)) "tags" dict))) -}}
{{- $transforms := dict -}}
{{- if $v.internalMetrics -}}
{{- $_ := set $sources "plexo_vector_metrics" (dict "type" "internal_metrics" "scrape_interval_secs" $every) -}}
{{- end -}}
{{- $gauges := list -}}
{{- if $v.probes.bus -}}
{{- $_ := set $sources "plexo_bus_probe" (dict "type" "http_client" "endpoint" (printf "%s/jsz?streams=true&consumers=true&config=true" $parts.bus.monitorUrl) "scrape_interval_secs" $every "decoding" (dict "codec" "json")) -}}
{{- $_ := set $transforms "plexo_bus_read" (dict "type" "remap" "inputs" (list "plexo_bus_probe") "source" (.context.Files.Get "vrl/bus.vrl" | trim)) -}}
{{- $gauges = append $gauges "plexo_bus_read" -}}
{{- end -}}
{{- if and $v.probes.rows $parts.logs.enabled -}}
{{- $_ := set $sources "plexo_logs_probe" (dict "type" "http_client" "endpoint" (printf "%s/select/logsql/stats_query" $parts.logs.url) "query" (dict "query" (list "* | stats by (plexo.service, plexo.carry) count() rows")) "scrape_interval_secs" $every "decoding" (dict "codec" "json")) -}}
{{- $_ := set $transforms "plexo_logs_read" (dict "type" "remap" "inputs" (list "plexo_logs_probe") "source" (.context.Files.Get "vrl/logs.vrl" | trim)) -}}
{{- $gauges = append $gauges "plexo_logs_read" -}}
{{- end -}}
{{- if and $v.probes.rows $parts.history.enabled -}}
{{- $_ := set $sources "plexo_history_probe" (dict "type" "http_client" "endpoint" $parts.history.url "auth" (dict "strategy" "basic" "user" "${PLEXO_HISTORY_USER}" "password" "${PLEXO_HISTORY_PASSWORD}") "query" (dict "query" (list "SELECT table, toFloat64(sum(rows)) AS rows, toFloat64(sum(bytes_on_disk)) AS bytes FROM system.parts WHERE active AND database = 'plexo' GROUP BY table FORMAT JSON")) "scrape_interval_secs" $every "decoding" (dict "codec" "json")) -}}
{{- $_ := set $transforms "plexo_history_read" (dict "type" "remap" "inputs" (list "plexo_history_probe") "source" (.context.Files.Get "vrl/history.vrl" | trim)) -}}
{{- $gauges = append $gauges "plexo_history_read" -}}
{{- end -}}
{{- if $gauges -}}
{{- $_ := set $transforms "plexo_probe_metrics" (dict "type" "log_to_metric" "all_metrics" true "metrics" list "inputs" $gauges) -}}
{{- end -}}
{{- $config := dict "data_dir" .state "sources" $sources "sinks" (dict "plexo_metrics_out" (dict "type" "prometheus_exporter" "inputs" (list "*_metrics") "address" (printf "%s:%d" .plan.host (int $parts.carrier.port)) "flush_period_secs" (int $v.metricsIdle) "suppress_timestamp" true)) -}}
{{- if $transforms -}}{{- $_ := set $config "transforms" $transforms -}}{{- end -}}
{{- include "pleme-lib.plexo.quoted" (toYaml $config) -}}
{{- end -}}
