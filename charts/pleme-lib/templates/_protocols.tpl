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
{{- if (.Values.alerting).enabled -}}
{{- $rules = append $rules (include "pleme-lib.protocol.alerting.resolved.v1" . | fromJson).group -}}
{{- end -}}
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
{{- if and (empty $streams) (empty $consumers) (empty $publishes) (empty $subscribes) (empty $e.kv) (empty $e.objects) (empty $e.serves) (empty $e.calls) -}}
{{- fail "evented is on but declares no stream, consumer, publish or subscribe subject, bucket, served or called subject: an empty contract promises nothing" -}}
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
{{- $d := include "pleme-lib.defaults.v1" . | fromJson -}}
{{- $kv := $e.kv | default dict -}}
{{- $objects := $e.objects | default dict -}}
{{- $serves := $e.serves | default list -}}
{{- $calls := $e.calls | default list -}}
{{- $derived := dict -}}
{{- $kvOut := dict -}}
{{- range $name, $k := $kv -}}
{{- if not (regexMatch "^[A-Za-z0-9_-]+$" $name) -}}
{{- fail (printf "evented.kv.%s: a bucket name takes letters, digits, - and _" $name) -}}
{{- end -}}
{{- $k = $k | default dict -}}
{{- $history := int (ternary (ternary (index $d "evented.kvHistory") $e.kvHistory (kindIs "invalid" $e.kvHistory)) $k.history (kindIs "invalid" $k.history)) -}}
{{- if or (lt $history 1) (gt $history 64) -}}
{{- fail (printf "evented.kv.%s.history %d is outside 1..64" $name $history) -}}
{{- end -}}
{{- $ttl := $k.ttl | default "0s" -}}
{{- $_ := set $kvOut $name (dict "history" $history "ttl" $ttl) -}}
{{- $spec := dict "subjects" (list (printf "$KV.%s.>" $name)) "retention" "limits" "storage" ($k.storage | default "file") "maxMsgsPerSubject" $history "maxAge" $ttl "duplicateWindow" "2m" "discard" "new" "denyDelete" true "allowDirect" true "allowRollupHdrs" true -}}
{{- with $k.replicas }}{{- $_ := set $spec "replicas" . -}}{{- end -}}
{{- with $k.maxBytes }}{{- $_ := set $spec "maxBytes" . -}}{{- end -}}
{{- $_ := set $derived (printf "KV_%s" $name) $spec -}}
{{- end -}}
{{- $objOut := dict -}}
{{- range $name, $o := $objects -}}
{{- if not (regexMatch "^[A-Za-z0-9_-]+$" $name) -}}
{{- fail (printf "evented.objects.%s: a bucket name takes letters, digits, - and _" $name) -}}
{{- end -}}
{{- $o = $o | default dict -}}
{{- $ttl := $o.ttl | default "0s" -}}
{{- $_ := set $objOut $name (dict "ttl" $ttl) -}}
{{- $spec := dict "subjects" (list (printf "$O.%s.C.>" $name) (printf "$O.%s.M.>" $name)) "retention" "limits" "storage" ($o.storage | default "file") "maxAge" $ttl "duplicateWindow" "2m" "discard" "new" "allowDirect" true "allowRollupHdrs" true -}}
{{- with $o.replicas }}{{- $_ := set $spec "replicas" . -}}{{- end -}}
{{- with $o.maxBytes }}{{- $_ := set $spec "maxBytes" . -}}{{- end -}}
{{- $_ := set $derived (printf "OBJ_%s" $name) $spec -}}
{{- end -}}
{{- range $name, $_ := $derived -}}
{{- if hasKey $streams $name -}}
{{- fail (printf "evented.streams.%s is also the stream of a declared bucket" $name) -}}
{{- end -}}
{{- end -}}
{{- $servesOut := list -}}
{{- range $i, $s := $serves -}}
{{- include "pleme-lib.protocol.subject.v1" (dict "where" (printf "evented.serves[%d].subject" $i) "subject" $s.subject) -}}
{{- $servesOut = append $servesOut (dict "subject" $s.subject "queueGroup" ($s.queueGroup | default $service)) -}}
{{- end -}}
{{- $callsOut := list -}}
{{- range $i, $c := $calls -}}
{{- include "pleme-lib.protocol.subject.v1" (dict "where" (printf "evented.calls[%d].subject" $i) "subject" $c.subject) -}}
{{- $t := $c.timeout | default $e.callTimeout | default (index $d "evented.callTimeout") -}}
{{- if not (regexMatch "^[0-9]+(ms|s|m)$" (toString $t)) -}}
{{- fail (printf "evented.calls[%d].timeout %q is not a duration like 30s" $i (toString $t)) -}}
{{- end -}}
{{- $callsOut = append $callsOut (dict "subject" $c.subject "timeout" $t) -}}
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
{{- with $kvOut }}{{- $_ := set $contract "kv" . -}}{{- end -}}
{{- with $objOut }}{{- $_ := set $contract "objects" . -}}{{- end -}}
{{- with $servesOut }}{{- $_ := set $contract "serves" . -}}{{- end -}}
{{- with $callsOut }}{{- $_ := set $contract "calls" . -}}{{- end -}}
{{- $dl := $e.deadLetter | default dict -}}
{{- $dlOn := ternary (index $d "evented.deadLetter.enabled") $dl.enabled (kindIs "invalid" $dl.enabled) -}}
{{- if and $dlOn $durables -}}
{{- $prefix := $dl.subject | default (printf "%s.dead" $service) -}}
{{- include "pleme-lib.protocol.subject.v1" (dict "where" "evented.deadLetter.subject" "subject" (printf "%s.max_deliver" $prefix)) -}}
{{- $advisories := list -}}
{{- range $dur := $durables -}}
{{- $advisories = append $advisories (printf "$JS.EVENT.ADVISORY.CONSUMER.MAX_DELIVERIES.%s" (replace "/" "." $dur)) -}}
{{- end -}}
{{- $_ := set $contract "deadLetter" (dict "subject" (printf "%s.max_deliver" $prefix) "advisories" $advisories) -}}
{{- end -}}
{{- $binding := dict "runtime" $pl.runtime "cloud" $pl.cloud "serverUrl" $b.serverUrl "executor" (ternary "node" "init-job" (eq $pl.runtime "engenho-native")) -}}
{{- toJson (dict "placement" $pl "service" $service "contract" $contract "binding" $binding "bind" $b "streams" (merge (deepCopy $derived) $streams) "consumers" $consumers "streamNames" $streamNames "durables" $durables) -}}
{{- end -}}

{{- define "pleme-lib.protocol.evented.v1" -}}
{{- if (.Values.evented).enabled -}}
{{- $r := include "pleme-lib.protocol.evented.resolved.v1" . | fromJson -}}
{{- $V := deepCopy .Values -}}
{{- $js := dict "enabled" true "serverUrl" $r.binding.serverUrl "streams" $r.streams "consumers" (.Values.evented.consumers | default dict) -}}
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

{{- define "pleme-lib.protocol.counters.v1" -}}
{{- $c := .counters -}}
{{- if kindIs "string" $c -}}
{{- $c = list $c -}}
{{- end -}}
{{- if or (not (kindIs "slice" $c)) (empty $c) -}}
{{- fail (printf "%s needs a counter name or a list of them" .where) -}}
{{- end -}}
{{- range $n := $c -}}
{{- if not (regexMatch "^[a-zA-Z_:][a-zA-Z0-9_:]*$" (toString $n)) -}}
{{- fail (printf "%s: %q is not a metric name" $.where (toString $n)) -}}
{{- end -}}
{{- end -}}
{{- toJson $c -}}
{{- end -}}

{{- define "pleme-lib.protocol.alerting.resolved.v1" -}}
{{- $a := .Values.alerting | default dict -}}
{{- $d := include "pleme-lib.defaults.v1" . | fromJson -}}
{{- $pl := include "pleme-lib.protocol.placement.v1" . | fromJson -}}
{{- if not (.Values.observable).enabled -}}
{{- fail "alerting is on but observable is off: alerting's rules are evaluated through observable's binding, so turn observable on" -}}
{{- end -}}
{{- $service := $a.service | default (include "pleme-lib.fullname" .) -}}
{{- if not (regexMatch "^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$" $service) -}}
{{- fail (printf "alerting.service %q must be a DNS label of at most 52 characters" $service) -}}
{{- end -}}
{{- $tick := int (ternary (index $d "alerting.tickSeconds") $a.tickSeconds (kindIs "invalid" $a.tickSeconds)) -}}
{{- $ticks := int (ternary (index $d "alerting.silentTicks") $a.silentTicks (kindIs "invalid" $a.silentTicks)) -}}
{{- if or (lt $tick 1) (lt $ticks 1) -}}
{{- fail "alerting.tickSeconds and alerting.silentTicks must be at least 1" -}}
{{- end -}}
{{- $severity := $a.severity | default (index $d "alerting.severity") -}}
{{- $gapFor := $a.gapFor | default (index $d "alerting.gapFor") -}}
{{- $gapWindow := $a.gapWindow | default (index $d "alerting.gapWindow") -}}
{{- $witnesses := $a.witnesses | default list -}}
{{- $gaps := $a.counterGaps | default list -}}
{{- if and (empty $witnesses) (empty $gaps) -}}
{{- fail "alerting is on but declares no witness and no counter gap: an empty contract promises nothing" -}}
{{- end -}}
{{- $rules := list -}}
{{- $names := dict -}}
{{- $cw := list -}}
{{- range $i, $w := $witnesses -}}
{{- $m := toString $w.metric -}}
{{- if not (regexMatch "^[a-zA-Z_:][a-zA-Z0-9_:]*$" $m) -}}
{{- fail (printf "alerting.witnesses[%d].metric %q is not a metric name" $i $m) -}}
{{- end -}}
{{- $age := mul $tick $ticks -}}
{{- if not (kindIs "invalid" $w.maxAgeSeconds) -}}
{{- $age = int $w.maxAgeSeconds -}}
{{- end -}}
{{- if lt (int $age) 1 -}}
{{- fail (printf "alerting.witnesses[%d].maxAgeSeconds must be at least 1" $i) -}}
{{- end -}}
{{- $name := $w.name | default (printf "%sSilent" (camelcase $m)) -}}
{{- if hasKey $names $name -}}
{{- fail (printf "alerting: two rules are named %s" $name) -}}
{{- end -}}
{{- $_ := set $names $name true -}}
{{- $expr := printf "(time() - max(%s) > %d) or absent(%s)" $m (int $age) $m -}}
{{- $summary := $w.summary | default (printf "%s has not advanced for %ds: %s is silent" $m (int $age) $service) -}}
{{- $rules = append $rules (dict "alert" $name "expr" $expr "for" "0m" "labels" (dict "severity" ($w.severity | default $severity)) "annotations" (dict "summary" $summary)) -}}
{{- $cw = append $cw (dict "name" $name "metric" $m "maxAgeSeconds" (int $age)) -}}
{{- end -}}
{{- $cg := list -}}
{{- range $i, $g := $gaps -}}
{{- $where := printf "alerting.counterGaps[%d]" $i -}}
{{- $in := include "pleme-lib.protocol.counters.v1" (dict "where" (printf "%s.in" $where) "counters" (index $g "in")) | fromJsonArray -}}
{{- $out := include "pleme-lib.protocol.counters.v1" (dict "where" (printf "%s.out" $where) "counters" $g.out) | fromJsonArray -}}
{{- $window := $g.window | default $gapWindow -}}
{{- $for := index $g "for" | default $gapFor -}}
{{- range $dur := list $window $for -}}
{{- if not (regexMatch "^[0-9]+(s|m|h|d)$" (toString $dur)) -}}
{{- fail (printf "%s: %q is not a duration like 10m" $where (toString $dur)) -}}
{{- end -}}
{{- end -}}
{{- $terms := list -}}
{{- range $c := $in -}}
{{- $terms = append $terms (printf "(sum(increase(%s[%s])) or vector(0))" $c $window) -}}
{{- end -}}
{{- $expr := join " + " $terms -}}
{{- range $c := $out -}}
{{- $expr = printf "%s - (sum(increase(%s[%s])) or vector(0))" $expr $c $window -}}
{{- end -}}
{{- $expr = printf "%s > 0" $expr -}}
{{- $name := $g.name | default (printf "%sGap" (camelcase (first $in))) -}}
{{- if hasKey $names $name -}}
{{- fail (printf "alerting: two rules are named %s" $name) -}}
{{- end -}}
{{- $_ := set $names $name true -}}
{{- $summary := $g.summary | default (printf "%s over %s exceeds %s for %s: what came in did not come out" (join " + " $in) $window (join " + " $out) $for) -}}
{{- $rules = append $rules (dict "alert" $name "expr" $expr "for" $for "labels" (dict "severity" ($g.severity | default $severity)) "annotations" (dict "summary" $summary)) -}}
{{- $cg = append $cg (dict "name" $name "in" $in "out" $out "window" $window "for" $for) -}}
{{- end -}}
{{- $contract := dict "protocol" "alerting" "version" "v1" "service" $service "witnesses" $cw "counterGaps" $cg -}}
{{- $binding := dict "runtime" $pl.runtime "cloud" $pl.cloud "evaluator" "observable" -}}
{{- toJson (dict "placement" $pl "service" $service "contract" $contract "binding" $binding "group" (dict "name" (printf "%s-alerting" $service) "rules" $rules)) -}}
{{- end -}}

{{- define "pleme-lib.protocol.alerting.v1" -}}
{{- if (.Values.alerting).enabled -}}
{{- $r := include "pleme-lib.protocol.alerting.resolved.v1" . | fromJson }}
---
{{ include "pleme-lib.protocol.contract.v1" (dict "root" . "service" $r.service "protocol" "alerting" "placement" $r.placement "contract" $r.contract "binding" $r.binding) }}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.protocol.secret-consuming.resolved.v1" -}}
{{- $s := .Values.secretConsuming | default dict -}}
{{- $d := include "pleme-lib.defaults.v1" . | fromJson -}}
{{- $pl := include "pleme-lib.protocol.placement.v1" . | fromJson -}}
{{- $service := $s.service | default (include "pleme-lib.fullname" .) -}}
{{- if not (regexMatch "^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$" $service) -}}
{{- fail (printf "secretConsuming.service %q must be a DNS label of at most 52 characters" $service) -}}
{{- end -}}
{{- $entries := include "pleme-lib.secret-ref.entries" . | fromYamlArray -}}
{{- if empty $entries -}}
{{- fail "secretConsuming is on but secretRefs is empty: an empty contract promises nothing" -}}
{{- end -}}
{{- $native := eq $pl.runtime "engenho-native" -}}
{{- $key := ternary "engenhoNative" "kubernetesOci" $native -}}
{{- $b := include "pleme-lib.protocol.bind.v1" (dict "runtime" $pl.runtime "bind" $s.bind) | fromJson -}}
{{- $binding := $b.binding | default (index $d (printf "secretConsuming.bind.%s.binding" $key)) -}}
{{- $allowed := ternary (list "node-file") (list "external-secret") $native -}}
{{- if not (has $binding $allowed) -}}
{{- fail (printf "secretConsuming.bind.%s.binding must be %s, got %q" $key (join " or " $allowed) $binding) -}}
{{- end -}}
{{- $secrets := list -}}
{{- $files := list -}}
{{- range $e := $entries -}}
{{- $secrets = append $secrets (dict "name" $e.secret "path" $e.path "file" $e.file) -}}
{{- $f := dict "name" $e.secret "store" $e.ref.store "key" $e.ref.key "path" $e.path "file" $e.file -}}
{{- with $e.ref.property -}}{{- $_ := set $f "property" . -}}{{- end -}}
{{- $files = append $files $f -}}
{{- end -}}
{{- $contract := dict "protocol" "secret-consuming" "version" "v1" "service" $service "secrets" $secrets -}}
{{- $out := dict "runtime" $pl.runtime "cloud" $pl.cloud "binding" $binding -}}
{{- toJson (dict "placement" $pl "service" $service "contract" $contract "binding" $out "files" $files) -}}
{{- end -}}

{{- define "pleme-lib.protocol.secret-consuming.v1" -}}
{{- if (.Values.secretConsuming).enabled -}}
{{- $r := include "pleme-lib.protocol.secret-consuming.resolved.v1" . | fromJson -}}
{{- $files := dict -}}
{{- if eq $r.binding.binding "node-file" -}}
{{- $_ := set $files "secrets.json" (toRawJson $r.files) -}}
{{- end }}
---
{{ include "pleme-lib.protocol.contract.v1" (dict "root" . "service" $r.service "protocol" "secret-consuming" "placement" $r.placement "contract" $r.contract "binding" $r.binding "files" $files) }}
{{- if eq $r.binding.binding "external-secret" }}
{{ include "pleme-lib.secret-ref" . }}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.protocol.model-using.resolved.v1" -}}
{{- $m := .Values.models | default dict -}}
{{- $d := include "pleme-lib.defaults.v1" . | fromJson -}}
{{- $pl := include "pleme-lib.protocol.placement.v1" . | fromJson -}}
{{- $service := $m.service | default (include "pleme-lib.fullname" .) -}}
{{- if not (regexMatch "^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$" $service) -}}
{{- fail (printf "models.service %q must be a DNS label of at most 52 characters" $service) -}}
{{- end -}}
{{- $grades := $m.grades | default (index $d "models.grades") -}}
{{- $routes := $m.routes | default (index $d "models.routes") -}}
{{- $seen := dict -}}
{{- $out := list -}}
{{- $socket := dict -}}
{{- range $i, $r := $routes -}}
{{- if not $r.class -}}
{{- fail (printf "models.routes[%d] needs a class: a task class, or * for every class" $i) -}}
{{- end -}}
{{- if empty $r.grades -}}
{{- fail (printf "models.routes[%d] (%s) needs at least one grade" $i $r.class) -}}
{{- end -}}
{{- range $g := $r.grades -}}
{{- if not (has $g $grades) -}}
{{- fail (printf "models.routes[%d] (%s): grade %q is not on the ladder %s" $i $r.class $g (join ", " $grades)) -}}
{{- end -}}
{{- end -}}
{{- $key := printf "%s/%s/%s" ($r.role | default "") $r.class ($r.layer | default "") -}}
{{- if hasKey $seen $key -}}
{{- fail (printf "models.routes[%d] repeats the route %s" $i $key) -}}
{{- end -}}
{{- $_ := set $seen $key true -}}
{{- $row := dict "class" $r.class "grades" $r.grades -}}
{{- range $k := list "role" "layer" "pin" "timeoutSeconds" "maxOutputTokens" -}}
{{- with index $r $k -}}{{- $_ := set $row $k . -}}{{- end -}}
{{- end -}}
{{- $out = append $out $row -}}
{{- if and (not $r.role) (not $r.layer) -}}
{{- $_ := set $socket $r.class (omit $row "class") -}}
{{- end -}}
{{- end -}}
{{- $b := $m.budget | default dict -}}
{{- $source := $b.source | default (index $d "models.budget.source") -}}
{{- if not (has $source (list "declaration" "values")) -}}
{{- fail (printf "models.budget.source must be declaration or values, got %q" $source) -}}
{{- end -}}
{{- $budget := dict "source" $source -}}
{{- if eq $source "values" -}}
{{- if kindIs "invalid" $b.microsPerDay -}}
{{- fail "models.budget.source is values: models.budget.microsPerDay is required" -}}
{{- end -}}
{{- $_ := set $budget "microsPerDay" (int64 $b.microsPerDay) -}}
{{- else if not (kindIs "invalid" $b.microsPerDay) -}}
{{- fail "models.budget.microsPerDay is set but the budget comes from the declaration: set models.budget.source values to bound it here" -}}
{{- end -}}
{{- $prefix := $m.subjectPrefix | default (index $d "models.subjectPrefix") -}}
{{- include "pleme-lib.protocol.subject.v1" (dict "where" "models.subjectPrefix" "subject" $prefix) -}}
{{- $contract := dict "protocol" "model-using" "version" "v1" "service" $service "grades" $grades "routes" $out "budget" $budget -}}
{{- $binding := dict "runtime" $pl.runtime "cloud" $pl.cloud "subjectPrefix" $prefix -}}
{{- toJson (dict "placement" $pl "service" $service "contract" $contract "binding" $binding "socket" (dict "routes" $socket)) -}}
{{- end -}}

{{- define "pleme-lib.protocol.model-using.v1" -}}
{{- if (.Values.models).enabled -}}
{{- $r := include "pleme-lib.protocol.model-using.resolved.v1" . | fromJson }}
---
{{ include "pleme-lib.protocol.contract.v1" (dict "root" . "service" $r.service "protocol" "model-using" "placement" $r.placement "contract" $r.contract "binding" $r.binding "files" (dict "routes.json" (toRawJson $r.socket))) }}
{{- end -}}
{{- end -}}
