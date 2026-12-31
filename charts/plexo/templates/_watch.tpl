{{- define "plexo.watch" -}}
{{- $plan := include "pleme-lib.plexo.plan" . | fromJson -}}
{{- $parts := $plan.parts -}}
{{- $w := .Values.watch -}}
{{- $rules := dict -}}
{{- $down := $w.componentDown -}}
{{- $resting := list -}}
{{- range $part, $key := dict "objects" "objectStore" "vectors" "vectors" "embedder" "embedder" -}}
{{- if and (index $parts $part).enabled (dig "scaleToZero" "enabled" false (index $.Values $key)) -}}{{- $resting = append $resting $part -}}{{- end -}}
{{- end -}}
{{- $awake := "" -}}
{{- if $resting -}}{{- $awake = printf ",part!~%q" (join "|" $resting) -}}{{- end -}}
{{- $_ := set $rules "PlexoPartDown" (dict "enabled" $down.enabled "expr" (printf "up{job=\"plexo\"%s} == 0" $awake) "for" $down.for "severity" $down.severity "summary" "{{ $labels.part }} does not answer at {{ $labels.instance }}") -}}
{{- if and $parts.objects.enabled $parts.metrics.enabled (not (has "objects" $resting)) (dig "metrics" "push" true .Values.objectStore) -}}
{{- $_ := set $rules "PlexoObjectsSilent" (dict "enabled" $down.enabled "expr" "absent_over_time(rustfs_start_total[10m])" "for" $down.for "severity" $down.severity "summary" "the object store has pushed no metric for 10 minutes") -}}
{{- end -}}
{{- if and $parts.bus.enabled $parts.carrier.enabled -}}
{{- $bus := $w.busDown -}}
{{- $_ := set $rules "PlexoBusDown" (dict "enabled" $bus.enabled "expr" (printf "time() - max(last_over_time(plexo_probe_timestamp{probe=\"bus\"}[1h])) > %d" (int $bus.after)) "for" $bus.for "severity" $bus.severity "summary" "the bus has not answered the carrier for {{ $value }} seconds") -}}
{{- $behind := $w.carrierBehind -}}
{{- $_ := set $rules "PlexoCarrierBehind" (dict "enabled" $behind.enabled "expr" (printf "plexo_bus_consumer_pending > %d" (int $behind.pending)) "for" $behind.for "severity" $behind.severity "summary" "{{ $value }} events of {{ $labels.stream }} wait for {{ $labels.consumer }}") -}}
{{- $errors := $w.carrierErrors -}}
{{- $_ := set $rules "PlexoCarrierErrors" (dict "enabled" $errors.enabled "expr" "sum(increase(vector_component_errors_total[2m])) by (component_id, error_type) > 0" "for" $errors.for "severity" $errors.severity "summary" "{{ $labels.component_id }} reports {{ $labels.error_type }}") -}}
{{- end -}}
{{- $missing := $w.tieMissing -}}
{{- if $parts.carrier.enabled -}}
{{- range $service, $tie := $plan.ties -}}
{{- if dig "enabled" true ($tie | default dict) -}}
{{- $_ := set $rules (printf "PlexoTieMissing-%s" $service) (dict "enabled" $missing.enabled "expr" (printf "absent(plexo_tie{service=%q})" $service) "for" $missing.for "severity" $missing.severity "summary" (printf "%s is listed as tied, and the carrier has not loaded its contract" $service)) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $disk := $w.diskNearLimit -}}
{{- $share := printf "%.2f" (divf $disk.percent 100) -}}
{{- $base := dict "enabled" $disk.enabled "for" $disk.for "severity" $disk.severity -}}
{{- if and $parts.bus.enabled $parts.carrier.enabled -}}
{{- $_ := set $rules "PlexoBusDiskNearLimit" (merge (dict "expr" (printf "plexo_bus_store_bytes / (plexo_bus_store_limit_bytes > 0) > %s" $share) "summary" "the bus file store is {{ $value | humanizePercentage }} full") $base) -}}
{{- $_ := set $rules "PlexoStreamNearLimit" (merge (dict "expr" (printf "plexo_bus_stream_bytes / (plexo_bus_stream_limit_bytes > 0) > %s" $share) "summary" "the stream {{ $labels.stream }} is {{ $value | humanizePercentage }} full") $base) -}}
{{- end -}}
{{- if $parts.logs.enabled -}}
{{- $_ := set $rules "PlexoLogsDiskNearLimit" (merge (dict "expr" (printf "sum(vl_data_size_bytes) > %s * %s" $share (include "pleme-lib.plexo.quantity" .Values.logs.maxDisk)) "summary" "the log store holds {{ $value | humanize1024 }}B, near its size; the oldest days go first") $base) -}}
{{- end -}}
{{- if $parts.metrics.enabled -}}
{{- $_ := set $rules "PlexoMetricsDiskNearLimit" (merge (dict "expr" (printf "sum(vm_data_size_bytes) > %s * %s" $share (include "pleme-lib.plexo.quantity" .Values.metrics.maxDisk)) "summary" "the metric store holds {{ $value | humanize1024 }}B, near its size") $base) -}}
{{- $_ := set $rules "PlexoFreeSpaceLow" (merge (dict "expr" "min(vm_free_disk_space_bytes) < 2 * max(vm_free_disk_space_limit_bytes)" "summary" "{{ $value | humanize1024 }}B are free on the metric store's disk; it stops taking writes at half of that") $base) -}}
{{- $series := $w.seriesNearCeiling -}}
{{- $_ := set $rules "PlexoSeriesNearCeiling" (dict "enabled" $series.enabled "expr" (printf "vm_hourly_series_limit_current_series / (vm_hourly_series_limit_max_series > 0) > %.2f" (divf $series.percent 100)) "for" $series.for "severity" $series.severity "summary" "{{ $value | humanizePercentage }} of the hourly series ceiling is used") -}}
{{- end -}}
{{- if and $parts.history.enabled $parts.carrier.enabled -}}
{{- $_ := set $rules "PlexoHistoryDiskNearLimit" (merge (dict "expr" (printf "sum(plexo_history_bytes) > %s * %s" $share (include "pleme-lib.plexo.quantity" .Values.history.maxDisk)) "summary" "the history store holds {{ $value | humanize1024 }}B, near its size") $base) -}}
{{- end -}}
{{- $_ := set $rules "PlexoHeartbeat" (dict "enabled" $w.heartbeat.enabled "expr" "vector(1)" "severity" "none" "summary" "the rules are evaluated") -}}
{{- toJson (dict "plexo-watch" (dict "enabled" $w.enabled "interval" $w.interval "rules" $rules)) -}}
{{- end -}}
