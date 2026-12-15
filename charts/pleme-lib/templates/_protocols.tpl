{{- define "pleme-lib.protocol.placement.v1" -}}
{{- $p := .Values.placement | default dict -}}
{{- $runtime := toString ($p.runtime | default "") -}}
{{- if not (has $runtime (list "engenho-native" "kubernetes-oci")) -}}
{{- fail (printf "placement.runtime must be engenho-native or kubernetes-oci, got %q: a protocol binds to the release's placement, which is declared per release and never inferred" $runtime) -}}
{{- end -}}
{{- $cloud := toString ($p.cloud | default "none") -}}
{{- if not (has $cloud (list "none" "aws" "gcp" "azure")) -}}
{{- fail (printf "placement.cloud must be one of none, aws, gcp, azure, got %q" $cloud) -}}
{{- end -}}
{{- toJson (dict "runtime" $runtime "cloud" $cloud) -}}
{{- end -}}

{{- define "pleme-lib.protocol.bind.v1" -}}
{{- $bind := .bind | default dict -}}
{{- if eq .runtime "engenho-native" -}}
{{- toJson ($bind.engenhoNative | default dict) -}}
{{- else -}}
{{- toJson ($bind.kubernetesOci | default dict) -}}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.protocol.contract.v1" -}}
{{- $root := .root -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ printf "%s-%s" .service .protocol | trunc 63 | trimSuffix "-" }}
  namespace: {{ include "pleme-lib.namespace" $root }}
  labels:
    {{- include "pleme-lib.labels" $root | nindent 4 }}
    protocols.pleme.io/{{ .protocol }}: v1
    protocols.pleme.io/runtime: {{ .placement.runtime }}
    protocols.pleme.io/cloud: {{ .placement.cloud }}
data:
  contract.json: {{ toRawJson .contract | quote }}
  binding.json: {{ toRawJson .binding | quote }}
  {{- range $key := keys (.files | default dict) | sortAlpha }}
  {{ $key }}: |
    {{- index $.files $key | nindent 4 }}
  {{- end }}
{{- end -}}

{{- define "pleme-lib.protocol.observable.resolved.v1" -}}
{{- $o := .Values.observable | default dict -}}
{{- $pl := include "pleme-lib.protocol.placement.v1" . | fromJson -}}
{{- $service := $o.service | default (include "pleme-lib.fullname" .) -}}
{{- if not (regexMatch "^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$" $service) -}}
{{- fail (printf "observable.service %q must be a DNS label of at most 52 characters" $service) -}}
{{- end -}}
{{- $m := $o.metrics | default dict -}}
{{- $metricsOn := or (not (hasKey $m "enabled")) $m.enabled -}}
{{- $path := $m.path | default "/metrics" -}}
{{- if not (hasPrefix "/" $path) -}}
{{- fail (printf "observable.metrics.path %q must start with /" $path) -}}
{{- end -}}
{{- $interval := $m.interval | default "30s" -}}
{{- $timeout := $m.scrapeTimeout | default "10s" -}}
{{- range $d := list $interval $timeout -}}
{{- if not (regexMatch "^[0-9]+(ms|s|m|h)$" $d) -}}
{{- fail (printf "observable.metrics interval and scrapeTimeout must be durations like 30s, got %q" $d) -}}
{{- end -}}
{{- end -}}
{{- $port := 0 -}}
{{- if $metricsOn -}}
{{- if kindIs "invalid" $m.port -}}
{{- fail "observable.metrics.port is required while metrics are on: it is the port the process serves metrics on, on every placement" -}}
{{- end -}}
{{- $port = int $m.port -}}
{{- if or (lt $port 1) (gt $port 65535) -}}
{{- fail (printf "observable.metrics.port %d is outside 1..65535" $port) -}}
{{- end -}}
{{- end -}}
{{- $logs := $o.logs | default dict -}}
{{- $logsOn := or (not (hasKey $logs "enabled")) $logs.enabled -}}
{{- $traces := $o.traces | default dict -}}
{{- $tracesOn := and (hasKey $traces "enabled") $traces.enabled -}}
{{- $rules := $o.rules | default list -}}
{{- $ruleNames := list -}}
{{- range $g := $rules -}}
{{- if or (not $g.name) (not $g.rules) -}}
{{- fail "observable.rules: every group needs a name and at least one rule" -}}
{{- end -}}
{{- $ruleNames = append $ruleNames $g.name -}}
{{- end -}}
{{- $dashboards := $o.dashboards | default list -}}
{{- $dashNames := list -}}
{{- range $d := $dashboards -}}
{{- if not (regexMatch "^[a-z0-9]([a-z0-9-]{0,40}[a-z0-9])?$" (toString $d.name)) -}}
{{- fail (printf "observable.dashboards: name %q must be a DNS label of at most 42 characters" (toString $d.name)) -}}
{{- end -}}
{{- if eq (len (compact (list $d.json $d.file))) 1 | not -}}
{{- fail (printf "observable.dashboards.%s needs exactly one of json or file" $d.name) -}}
{{- end -}}
{{- $dashNames = append $dashNames $d.name -}}
{{- end -}}
{{- $b := include "pleme-lib.protocol.bind.v1" (dict "runtime" $pl.runtime "bind" $o.bind) | fromJson -}}
{{- $otlp := "" -}}
{{- if $tracesOn -}}
{{- $otlp = include "pleme-lib.telemetry-endpoint" (list "traces" (dict "endpoint" ($b.otlp | default ""))) -}}
{{- if not $otlp -}}
{{- fail (printf "observable.traces is on: observable.bind.%s.otlp must name the OTLP/HTTP endpoint" (ternary "engenhoNative" "kubernetesOci" (eq $pl.runtime "engenho-native"))) -}}
{{- end -}}
{{- end -}}
{{- $binding := dict "runtime" $pl.runtime "cloud" $pl.cloud -}}
{{- if eq $pl.runtime "engenho-native" -}}
{{- if and $metricsOn (not $b.host) -}}
{{- fail "observable.bind.engenhoNative.host is required while metrics are on: the node's metrics store scrapes host:metrics.port" -}}
{{- end -}}
{{- $_ := set $binding "stack" "node" -}}
{{- if $metricsOn -}}
{{- $_ := set $binding "target" (printf "%s:%d" $b.host $port) -}}
{{- end -}}
{{- else -}}
{{- $flavor := $b.flavor | default "vm" -}}
{{- if not (has $flavor (list "vm" "prometheus")) -}}
{{- fail (printf "observable.bind.kubernetesOci.flavor must be vm or prometheus, got %q" $flavor) -}}
{{- end -}}
{{- if and $metricsOn (not $b.portName) -}}
{{- fail "observable.bind.kubernetesOci.portName is required while metrics are on: the Service port name that serves metrics.port" -}}
{{- end -}}
{{- $_ := set $binding "stack" $flavor -}}
{{- if $metricsOn -}}
{{- $_ := set $binding "portName" $b.portName -}}
{{- end -}}
{{- end -}}
{{- if $tracesOn -}}
{{- $_ := set $binding "otlp" $otlp -}}
{{- end -}}
{{- $metrics := dict "enabled" $metricsOn -}}
{{- if $metricsOn -}}
{{- $metrics = dict "enabled" true "port" $port "path" $path "interval" $interval "scrapeTimeout" $timeout -}}
{{- end -}}
{{- $contract := dict "protocol" "observable" "version" "v1" "service" $service "metrics" $metrics "logs" (dict "enabled" $logsOn "sink" "stdout") "traces" (dict "enabled" $tracesOn) "rules" $ruleNames "dashboards" $dashNames -}}
{{- toJson (dict "placement" $pl "service" $service "contract" $contract "binding" $binding "rules" $rules "dashboards" $dashboards "metricsOn" $metricsOn "tracesOn" $tracesOn "otlp" $otlp) -}}
{{- end -}}

{{- define "pleme-lib.protocol.observable.v1" -}}
{{- if (.Values.observable).enabled -}}
{{- $r := include "pleme-lib.protocol.observable.resolved.v1" . | fromJson -}}
{{- $files := dict -}}
{{- if $r.rules -}}
{{- $_ := set $files "rules.yaml" (toYaml (dict "groups" $r.rules)) -}}
{{- end -}}
{{- if eq $r.placement.runtime "engenho-native" -}}
{{- if $r.metricsOn -}}
{{- $_ := set $files "scrape.json" (toJson (dict $r.service (list $r.binding.target))) -}}
{{- end -}}
{{- range $d := $r.dashboards -}}
{{- $json := $d.json -}}
{{- if not $json -}}
{{- $json = $.Files.Get $d.file -}}
{{- end -}}
{{- $_ := set $files (printf "dashboard-%s.json" $d.name) $json -}}
{{- end -}}
{{- end }}
---
{{ include "pleme-lib.protocol.contract.v1" (dict "root" . "service" $r.service "protocol" "observable" "placement" $r.placement "contract" $r.contract "binding" $r.binding "files" $files) }}
{{- if eq $r.placement.runtime "kubernetes-oci" -}}
{{- $scrape := dict "enabled" $r.metricsOn -}}
{{- if $r.metricsOn -}}
{{- $scrape = dict "enabled" true "port" $r.binding.portName "path" $r.contract.metrics.path "interval" $r.contract.metrics.interval "scrapeTimeout" $r.contract.metrics.scrapeTimeout -}}
{{- end -}}
{{- $V := deepCopy .Values -}}
{{- $_ := set $V "observability" (dict "flavor" $r.binding.stack "scrape" $scrape "rules" (dict "enabled" (not (empty $r.rules)) "groups" $r.rules) "dashboards" $r.dashboards) -}}
{{- $ctx := dict "Values" $V "Chart" .Chart "Release" .Release "Template" .Template "Capabilities" .Capabilities "Files" .Files }}
{{ include "pleme-lib.observabilityBundle" $ctx }}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.protocol.observable.v1.env" -}}
{{- if (.Values.observable).enabled -}}
{{- $r := include "pleme-lib.protocol.observable.resolved.v1" . | fromJson -}}
{{- $out := list (dict "name" "OTEL_SERVICE_NAME" "value" $r.service) -}}
{{- if $r.tracesOn -}}
{{- $out = append $out (dict "name" "OTEL_EXPORTER_OTLP_ENDPOINT" "value" $r.otlp) -}}
{{- end -}}
{{- toYaml $out -}}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.protocol.env.v1" -}}
{{- $out := list -}}
{{- $observable := include "pleme-lib.protocol.observable.v1.env" . -}}
{{- if $observable -}}
{{- if include "pleme-lib.telemetry-endpoint" (list "traces" ((.Values.telemetry | default dict).traces)) -}}
{{- fail "telemetry.traces and observable both set OTEL_SERVICE_NAME: declare traces under observable alone" -}}
{{- end -}}
{{- $out = concat $out (fromYamlArray $observable) -}}
{{- end -}}
{{- with include "pleme-lib.protocol.evented.v1.env" . -}}
{{- $out = concat $out (fromYamlArray .) -}}
{{- end -}}
{{- with $out -}}{{- toYaml . -}}{{- end -}}
{{- end -}}

{{- define "pleme-lib.protocol.subject.v1" -}}
{{- if not (regexMatch "^(([^.\\s*>]+|\\*)\\.)*([^.\\s*>]+|\\*|>)$" (toString .subject)) -}}
{{- fail (printf "%s: %q is not a NATS subject (dot-separated tokens; * is a whole token; > only last)" .where (toString .subject)) -}}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.protocol.evented.resolved.v1" -}}
{{- $e := .Values.evented | default dict -}}
{{- $pl := include "pleme-lib.protocol.placement.v1" . | fromJson -}}
{{- $service := $e.service | default (include "pleme-lib.fullname" .) -}}
{{- if not (regexMatch "^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$" $service) -}}
{{- fail (printf "evented.service %q must be a DNS label of at most 52 characters" $service) -}}
{{- end -}}
{{- $streams := $e.streams | default dict -}}
{{- $consumers := $e.consumers | default dict -}}
{{- $publishes := $e.publishes | default list -}}
{{- $subscribes := $e.subscribes | default list -}}
{{- if and (empty $streams) (empty $consumers) (empty $publishes) (empty $subscribes) -}}
{{- fail "evented is on but declares no stream, consumer, publish or subscribe subject: an empty contract promises nothing" -}}
{{- end -}}
{{- range $name, $s := $streams -}}
{{- range $subject := $s.subjects | default list -}}
{{- include "pleme-lib.protocol.subject.v1" (dict "where" (printf "evented.streams.%s.subjects" $name) "subject" $subject) -}}
{{- end -}}
{{- if empty $s.subjects -}}
{{- fail (printf "evented.streams.%s needs at least one subject" $name) -}}
{{- end -}}
{{- end -}}
{{- range $subject := $publishes -}}
{{- include "pleme-lib.protocol.subject.v1" (dict "where" "evented.publishes" "subject" $subject) -}}
{{- end -}}
{{- range $subject := $subscribes -}}
{{- include "pleme-lib.protocol.subject.v1" (dict "where" "evented.subscribes" "subject" $subject) -}}
{{- end -}}
{{- $b := include "pleme-lib.protocol.bind.v1" (dict "runtime" $pl.runtime "bind" $e.bind) | fromJson -}}
{{- $key := ternary "engenhoNative" "kubernetesOci" (eq $pl.runtime "engenho-native") -}}
{{- if not (regexMatch "^(nats|tls)://[^ ]+$" ($b.serverUrl | default "")) -}}
{{- fail (printf "evented.bind.%s.serverUrl must be a nats:// or tls:// url, got %q: the broker is bound per placement" $key ($b.serverUrl | default "")) -}}
{{- end -}}
{{- $streamNames := keys $streams | sortAlpha -}}
{{- $durables := list -}}
{{- range $stream := keys $consumers | sortAlpha -}}
{{- range $name := keys (index $consumers $stream) | sortAlpha -}}
{{- $durables = append $durables (printf "%s/%s" $stream $name) -}}
{{- end -}}
{{- end -}}
{{- $contract := dict "protocol" "evented" "version" "v1" "service" $service "streams" $streams "consumers" $consumers "publishes" $publishes "subscribes" $subscribes -}}
{{- $binding := dict "runtime" $pl.runtime "cloud" $pl.cloud "serverUrl" $b.serverUrl "executor" (ternary "node" "init-job" (eq $pl.runtime "engenho-native")) -}}
{{- toJson (dict "placement" $pl "service" $service "contract" $contract "binding" $binding "bind" $b "streams" $streams "consumers" $consumers "streamNames" $streamNames "durables" $durables) -}}
{{- end -}}

{{- define "pleme-lib.protocol.evented.v1" -}}
{{- if (.Values.evented).enabled -}}
{{- $r := include "pleme-lib.protocol.evented.resolved.v1" . | fromJson -}}
{{- $V := deepCopy .Values -}}
{{- $js := dict "enabled" true "serverUrl" $r.binding.serverUrl "streams" (.Values.evented.streams | default dict) "consumers" (.Values.evented.consumers | default dict) -}}
{{- range $k := list "clusterSize" "credsSecret" "nkeySecret" "tls" "driftCheck" -}}
{{- if hasKey $r.bind $k -}}
{{- $_ := set $js $k (index $r.bind $k) -}}
{{- end -}}
{{- end -}}
{{- $_ := set $V "jetstream" $js -}}
{{- $_ := set $V "jetstreamInit" ($r.bind.init | default (.Values.jetstreamInit | default dict)) -}}
{{- $ctx := dict "Values" $V "Chart" .Chart "Release" .Release "Template" .Template "Capabilities" .Capabilities "Files" .Files -}}
{{- include "pleme-lib.jetstream.validate" $ctx -}}
{{- $files := dict -}}
{{- if eq $r.placement.runtime "engenho-native" -}}
{{- $spec := include "pleme-lib.jetstream.specData" $ctx | fromYaml -}}
{{- range $k, $v := $spec -}}
{{- $_ := set $files $k $v -}}
{{- end -}}
{{- end }}
---
{{ include "pleme-lib.protocol.contract.v1" (dict "root" . "service" $r.service "protocol" "evented" "placement" $r.placement "contract" $r.contract "binding" $r.binding "files" $files) }}
{{- if eq $r.placement.runtime "kubernetes-oci" }}
{{ include "pleme-lib.jetstream" $ctx }}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.protocol.evented.v1.env" -}}
{{- if (.Values.evented).enabled -}}
{{- $r := include "pleme-lib.protocol.evented.resolved.v1" . | fromJson -}}
{{- toYaml (list (dict "name" "NATS_URL" "value" $r.binding.serverUrl)) -}}
{{- end -}}
{{- end -}}
