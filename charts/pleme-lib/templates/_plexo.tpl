{{- define "pleme-lib.plexo.plan" -}}
{{- $g := (.Values.global | default dict).plexo | default dict -}}
{{- $runtime := toString ($g.runtime | default "oci") -}}
{{- if not (has $runtime (list "oci" "native")) -}}
{{- fail (printf "pleme-lib.plexo: global.plexo.runtime %q is not one of oci|native" $runtime) -}}
{{- end -}}
{{- $native := eq $runtime "native" -}}
{{- $host := toString ($g.host | default (ternary "127.0.0.1" "0.0.0.0" $native)) -}}
{{- $release := toString ($g.release | default .Release.Name) -}}
{{- $namespace := toString ($g.namespace | default .Release.Namespace) -}}
{{- $defaults := dict "bus" (dict "port" 4222 "monitorPort" 8222) "carrier" (dict "port" 9598) "logs" (dict "port" 9428) "metrics" (dict "port" 8428) "history" (dict "port" 8123) "rules" (dict "port" 8880) "objects" (dict "port" 9000 "consolePort" 9001) "vectors" (dict "port" 6333 "grpcPort" 6334) "embedder" (dict "port" 8090) "taps" dict "roles" dict -}}
{{- $parts := dict -}}
{{- range $part, $ports := $defaults -}}
{{- $given := index $g $part | default dict -}}
{{- $name := printf "%s-%s" $release $part | trunc 52 | trimSuffix "-" -}}
{{- if and (eq $part "bus") (contains "bus" $release) -}}{{- $name = $release -}}{{- end -}}
{{- $dial := ternary (ternary "127.0.0.1" $host (eq $host "0.0.0.0")) (printf "%s.%s.svc" $name $namespace) $native -}}
{{- $entry := dict "enabled" (dig "enabled" (and (not (empty $g)) (not (has $part (list "taps" "roles" "objects" "vectors" "embedder")))) $given) "name" $name "dial" $dial "auth" ($given.auth | default dict) -}}
{{- range $key, $port := $ports -}}{{- $_ := set $entry $key (int (index $given $key | default $port)) -}}{{- end -}}
{{- if hasKey $entry "port" -}}
{{- $_ := set $entry "url" (toString ($given.url | default (printf "%s://%s:%d" (ternary "nats" "http" (eq $part "bus")) $dial (int $entry.port)))) -}}
{{- end -}}
{{- if hasKey $entry "monitorPort" -}}
{{- $_ := set $entry "monitorUrl" (toString ($given.monitorUrl | default (printf "http://%s:%d" $dial (int $entry.monitorPort)))) -}}
{{- end -}}
{{- if hasKey $entry "grpcPort" -}}
{{- $_ := set $entry "grpcUrl" (toString ($given.grpcUrl | default (printf "http://%s:%d" $dial (int $entry.grpcPort)))) -}}
{{- end -}}
{{- $_ := set $entry "told" (not (empty $given.url)) -}}
{{- $_ := set $parts $part $entry -}}
{{- end -}}
{{- toJson (dict "present" (not (empty $g)) "runtime" $runtime "host" $host "stateRoot" (toString ($g.stateRoot | default "")) "tools" (toString ($g.tools | default "")) "release" $release "namespace" $namespace "parts" $parts "ties" ($g.ties | default dict)) -}}
{{- end -}}

{{- define "pleme-lib.plexo.id" -}}
{{- regexReplaceAll "[^A-Za-z0-9]+" (toString .) "_" -}}
{{- end -}}

{{- define "pleme-lib.plexo.closure" -}}
{{- $path := trimPrefix "nix:" (toString .closure) -}}
{{- if not (regexMatch "^/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._?=-]+$" $path) -}}
{{- fail (printf "pleme-lib.plexo: %s runs native, so it needs %s, the /nix/store path of its closure (got %q)" .who .key (toString .closure)) -}}
{{- end -}}
{{- $path -}}
{{- end -}}

{{- define "pleme-lib.plexo.days" -}}
{{- $age := toString . -}}
{{- if not (regexMatch "^[1-9][0-9]*(h|d|w|y)$" $age) -}}
{{- fail (printf "pleme-lib.plexo: the age %q is not a number with h, d, w or y" $age) -}}
{{- end -}}
{{- $unit := dict "h" "HOUR" "d" "DAY" "w" "WEEK" "y" "YEAR" -}}
{{- printf "INTERVAL %s %s" (regexFind "^[0-9]+" $age) (index $unit (regexFind "[a-z]$" $age)) -}}
{{- end -}}

{{- define "pleme-lib.plexo.quantity" -}}
{{- $s := trimSuffix "B" (toString .) -}}
{{- if not (regexMatch "^[0-9]+([KMGT]i?)?$" $s) -}}
{{- fail (printf "pleme-lib.plexo: the size %q is not a number with an optional K, M, G or T (1024-based)" (toString .)) -}}
{{- end -}}
{{- $n := int64 (regexFind "^[0-9]+" $s) -}}
{{- $unit := regexFind "[KMGT]" $s -}}
{{- $scale := dict "K" 1024 "M" 1048576 "G" 1073741824 "T" 1099511627776 -}}
{{- if $unit -}}{{- mul $n (int64 (index $scale $unit)) -}}{{- else -}}{{- $n -}}{{- end -}}
{{- end -}}

{{- define "pleme-lib.plexo.quoted" -}}
{{- regexReplaceAll "(?m)^(\\s*(?:user|password): )(\\$\\{[A-Z_]+\\})$" . "${1}'${2}'" -}}
{{- end -}}

{{- define "pleme-lib.plexo.vrl.path" -}}
{{- toJson (splitList "." (toString .)) -}}
{{- end -}}

{{- define "pleme-lib.plexo.envList" -}}
{{- $out := list -}}
{{- range $name, $value := . -}}
{{- if kindIs "map" $value -}}
{{- $out = append $out (merge (dict "name" $name) $value) -}}
{{- else -}}
{{- $out = append $out (dict "name" $name "value" (toString $value)) -}}
{{- end -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}

{{- define "pleme-lib.plexo.bus" -}}
{{- $plan := include "pleme-lib.plexo.plan" . | fromJson -}}
{{- $given := (.Values.plexo | default dict).bus | default dict -}}
{{- $auth := $given.auth | default $plan.parts.bus.auth | default dict -}}
{{- toJson (dict "url" (toString ($given.url | default $plan.parts.bus.url)) "subjectRoot" (toString ($given.subjectRoot | default "")) "auth" $auth) -}}
{{- end -}}

{{- define "pleme-lib.plexo.auth.env" -}}
{{- $out := list -}}
{{- if .auth.secretName -}}
{{- $out = append $out (dict "name" .user "valueFrom" (dict "secretKeyRef" (dict "name" .auth.secretName "key" (.auth.userKey | default "user")))) -}}
{{- $out = append $out (dict "name" .password "valueFrom" (dict "secretKeyRef" (dict "name" .auth.secretName "key" (.auth.passwordKey | default "password")))) -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}

{{- define "pleme-lib.plexo.credentials" -}}
{{- $names := dict "objects" (list (list "PLEXO_OBJECTS_ACCESS_KEY" "userKey" "user") (list "PLEXO_OBJECTS_SECRET_KEY" "passwordKey" "password")) "vectors" (list (list "PLEXO_VECTORS_API_KEY" "passwordKey" "password")) "embedder" (list (list "PLEXO_EMBEDDER_API_KEY" "passwordKey" "password")) -}}
{{- $auth := .auth | default dict -}}
{{- range $key, $_ := $auth -}}
{{- if not (has $key (list "secretName" "userKey" "passwordKey")) -}}
{{- fail (printf "pleme-lib.plexo: global.plexo.%s.auth.%s is not read. A credential is a Secret reference: secretName, userKey, passwordKey" $.part $key) -}}
{{- end -}}
{{- end -}}
{{- $out := list -}}
{{- if $auth.secretName -}}
{{- range $i, $row := index $names .part -}}
{{- $name := index $row 0 -}}
{{- if $.as -}}{{- $name = index $.as $i -}}{{- end -}}
{{- $out = append $out (dict "name" $name "valueFrom" (dict "secretKeyRef" (dict "name" $auth.secretName "key" (index $auth (index $row 1) | default (index $row 2))))) -}}
{{- end -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}

{{- define "pleme-lib.plexo.sealed" -}}
{{- range $name, $value := .env | default dict -}}
{{- if regexMatch "(?i)(KEY|SECRET|PASSWORD|TOKEN|CREDENTIALS?)$" $name -}}
{{- $ref := dict -}}
{{- if and (kindIs "map" $value) (not (hasKey ($value | default dict) "value")) -}}{{- $ref = ($value.valueFrom | default dict).secretKeyRef | default dict -}}{{- end -}}
{{- if not (and $ref.name $ref.key) -}}
{{- fail (printf "pleme-lib.plexo: %s takes %s from a Secret only. Name the Secret in %s, or give env.%s.valueFrom.secretKeyRef" $.who $name $.auth $name) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- range $flag := .flags | default list -}}
{{- range $arg := $.args | default list -}}
{{- if or (eq (toString $arg) $flag) (hasPrefix (printf "%s=" $flag) (toString $arg)) -}}
{{- fail (printf "pleme-lib.plexo: %s takes no %s argument, which would write the credential into the pod. Name a Secret in %s" $.who $flag $.auth) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.plexo.env" -}}
{{- $bus := include "pleme-lib.plexo.bus" . | fromJson -}}
{{- $g := (.Values.global | default dict).plexo | default dict -}}
{{- $told := or ((.Values.plexo | default dict).bus | default dict).url $g.release ($g.bus | default dict).url (eq (toString $g.runtime) "native") -}}
{{- if and .Chart.IsRoot (not $told) -}}
{{- fail "pleme-lib.plexo: the address of the bus is not known. Set global.plexo.release to the release of the stack, or plexo.bus.url" -}}
{{- end -}}
{{- $out := include "pleme-lib.plexo.auth.env" (dict "auth" $bus.auth "user" "NATS_USER" "password" "NATS_PASSWORD") | fromJsonArray -}}
{{- $out = append $out (dict "name" "NATS_URL" "value" $bus.url) -}}
{{- with $bus.subjectRoot -}}
{{- $out = append $out (dict "name" "PLEXO_SUBJECT_ROOT" "value" .) -}}
{{- end -}}
{{- $plan := include "pleme-lib.plexo.plan" . | fromJson -}}
{{- range $part := list "objects" "vectors" "embedder" -}}
{{- $p := index $plan.parts $part -}}
{{- if or $p.enabled $p.told -}}
{{- $out = append $out (dict "name" (printf "PLEXO_%s_URL" (upper $part)) "value" $p.url) -}}
{{- with $p.grpcUrl -}}{{- $out = append $out (dict "name" (printf "PLEXO_%s_GRPC_URL" (upper $part)) "value" .) -}}{{- end -}}
{{- $out = concat $out (include "pleme-lib.plexo.credentials" (dict "part" $part "auth" $p.auth) | fromJsonArray) -}}
{{- end -}}
{{- end -}}
{{- toYaml $out -}}
{{- end -}}

{{- define "pleme-lib.plexo.ties" -}}
{{- $plan := include "pleme-lib.plexo.plan" . | fromJson -}}
{{- $out := dict -}}
{{- if $plan.present -}}
{{- $_ := set $out (printf "%s-self" $plan.release) (dict "optional" true) -}}
{{- range $part := list "taps" "roles" -}}
{{- if (index $plan.parts $part).enabled -}}{{- $_ := set $out (index $plan.parts $part).name (dict "optional" true) -}}{{- end -}}
{{- end -}}
{{- end -}}
{{- range $service, $tie := $plan.ties -}}
{{- $tie = $tie | default dict -}}
{{- if dig "enabled" true $tie -}}
{{- $_ := set $out $service (dict "optional" (dig "optional" true $tie) "revision" (toString ($tie.revision | default ""))) -}}
{{- end -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}

{{- define "pleme-lib.plexo.tieFiles" -}}
{{- $out := list -}}
{{- $prefix := .prefix | default "" -}}
{{- $keys := .keys -}}
{{- range $service, $tie := include "pleme-lib.plexo.ties" .context | fromJson -}}
{{- range $key := $keys -}}
{{- $out = append $out (dict "configMap" (printf "%s-plexo" $service) "key" $key "path" (printf "%s%s.%s" $prefix $service $key) "optional" $tie.optional "revision" ($tie.revision | default "")) -}}
{{- end -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}

{{- define "pleme-lib.plexo.vrl.event" -}}
{{- $lines := list
  "raw = to_string(.message) ?? \"\""
  "subject = to_string(.subject) ?? \"\""
  "parsed = parse_json(raw) ?? null"
  "if is_object(parsed) { . = object!(parsed) } else { . = {\"message\": raw} }"
  "at = now()" -}}
{{- with .timeField -}}
{{- $lines = concat $lines (list
  (printf "stamp = get(., %s) ?? null" (include "pleme-lib.plexo.vrl.path" .))
  "if is_string(stamp) { at = parse_timestamp(stamp, \"%+\") ?? at }"
  "number = to_int(stamp) ?? 0"
  "if number > 99999999999 { at = from_unix_timestamp(number, unit: \"milliseconds\") ?? at } else if number > 0 { at = from_unix_timestamp(number) ?? at }") -}}
{{- end -}}
{{- $lines = concat $lines (list
  (printf ".plexo = {\"service\": %s, \"carry\": %s, \"stream\": %s, \"subject\": subject}" (toJson .service) (toJson .carry) (toJson .stream))
  "%plexo.at = at"
  "%plexo.raw = raw") -}}
{{- join "\n" $lines -}}
{{- end -}}

{{- define "pleme-lib.plexo.vrl.logs" -}}
{{- $lines := list "text = \"\"" -}}
{{- with .messageField -}}
{{- $lines = append $lines (printf "text = to_string(get(., %s) ?? null) ?? \"\"" (include "pleme-lib.plexo.vrl.path" .)) -}}
{{- end -}}
{{- $lines = concat $lines (list
  "if text == \"\" { text = to_string(%plexo.raw) ?? \"\" }"
  "._msg = text"
  "._time = to_string(%plexo.at) ?? \"\"") -}}
{{- join "\n" $lines -}}
{{- end -}}

{{- define "pleme-lib.plexo.vrl.history" -}}
{{- $lines := list
  "event = ."
  "row = {\"time\": to_string(%plexo.at) ?? \"\", \"subject\": event.plexo.subject, \"event\": %plexo.raw}" -}}
{{- range $column, $c := .columns -}}
{{- $lines = concat $lines (list
  (printf "value = get(event, %s) ?? null" (include "pleme-lib.plexo.vrl.path" ($c.field | default $column)))
  (ternary "if is_object(value) { value = encode_json(value) }" "if is_object(value) || is_array(value) { value = encode_json(value) }" (hasPrefix "Array" $c.type))
  (printf "row = set!(row, [%s], value)" (toJson $column))) -}}
{{- end -}}
{{- $lines = append $lines ". = row" -}}
{{- join "\n" $lines -}}
{{- end -}}

{{- define "pleme-lib.plexo.vrl.metric" -}}
{{- $lines := list "value = 1" -}}
{{- with .field -}}
{{- $lines = concat (list
  (printf "value = get(., %s) ?? null" (include "pleme-lib.plexo.vrl.path" .))
  "if is_boolean(value) { value = if value == true { 1 } else { 0 } }"
  "number, err = to_float(value)"
  "if is_null(value) || err != null { abort }"
  "value = number") list -}}
{{- end -}}
{{- $lines = append $lines "labels = {}" -}}
{{- range $label, $field := .labels -}}
{{- $lines = append $lines (printf "labels.%s = to_string(get(., %s) ?? null) ?? \"\"" $label (include "pleme-lib.plexo.vrl.path" $field)) -}}
{{- end -}}
{{- $lines = append $lines ". = {\"value\": value, \"labels\": labels}" -}}
{{- join "\n" $lines -}}
{{- end -}}

{{- define "pleme-lib.plexo.table" -}}
{{- $where := .where -}}
{{- if not (regexMatch "^[A-Za-z_][A-Za-z0-9_]*$" .name) -}}
{{- fail (printf "%s: the table name %q may hold letters, digits and _ only" $where .name) -}}
{{- end -}}
{{- $columns := list -}}
{{- $names := list -}}
{{- if .event -}}
{{- $columns = list "`time` DateTime64(3)" "`subject` LowCardinality(String)" "`event` String CODEC(ZSTD(3))" -}}
{{- $names = list "time" "subject" "event" -}}
{{- end -}}
{{- $alters := list -}}
{{- range $column, $c := .columns -}}
{{- if not (regexMatch "^[A-Za-z_][A-Za-z0-9_]*$" $column) -}}
{{- fail (printf "%s: the column name %q may hold letters, digits and _ only" $where $column) -}}
{{- end -}}
{{- if has $column $names -}}
{{- fail (printf "%s: the column %q is already part of every event row" $where $column) -}}
{{- end -}}
{{- if not (regexMatch "^[A-Za-z][A-Za-z0-9_(), '=.-]*$" (toString $c.type)) -}}
{{- fail (printf "%s: the column %q needs a ClickHouse type, got %q" $where $column (toString $c.type)) -}}
{{- end -}}
{{- $names = append $names $column -}}
{{- $columns = append $columns (printf "`%s` %s" $column $c.type) -}}
{{- $alters = append $alters (printf "ALTER TABLE plexo.%s ADD COLUMN IF NOT EXISTS `%s` %s" $.name $column $c.type) -}}
{{- end -}}
{{- $order := .orderBy | default (list "time") -}}
{{- range $column := $order -}}
{{- if not (has $column $names) -}}
{{- fail (printf "%s: orderBy names %q, which is not a column of the table (%s)" $where $column (join ", " $names)) -}}
{{- end -}}
{{- end -}}
{{- $time := .timeColumn | default "time" -}}
{{- $ddl := printf "CREATE TABLE IF NOT EXISTS plexo.%s (%s) ENGINE = MergeTree" .name (join ", " $columns) -}}
{{- if has $time $names -}}{{- $ddl = printf "%s PARTITION BY toYYYYMM(`%s`)" $ddl $time -}}{{- end -}}
{{- $ddl = printf "%s ORDER BY (`%s`)" $ddl (join "`, `" $order) -}}
{{- $queries := prepend $alters $ddl -}}
{{- with .ttl -}}
{{- if not (has $time $names) -}}
{{- fail (printf "%s: ttl needs a time column, and %q is not a column of the table" $where $time) -}}
{{- end -}}
{{- $queries = append $queries (printf "ALTER TABLE plexo.%s MODIFY TTL toDateTime(`%s`) + %s" $.name $time (include "pleme-lib.plexo.days" .)) -}}
{{- end -}}
{{- toJson $queries -}}
{{- end -}}

{{- define "pleme-lib.plexo.ruleGroup" -}}
{{- $rules := list -}}
{{- $group := .group -}}
{{- range $name, $r := .spec.rules -}}
{{- if dig "enabled" true $r -}}
{{- if not $r.expr -}}
{{- fail (printf "pleme-lib.plexo: the rule %s/%s needs expr" $group $name) -}}
{{- end -}}
{{- if $r.record -}}
{{- $rule := dict "record" $name "expr" $r.expr -}}
{{- with $r.labels -}}{{- $_ := set $rule "labels" . -}}{{- end -}}
{{- $rules = append $rules $rule -}}
{{- else -}}
{{- $labels := merge (dict "severity" ($r.severity | default "warning")) ($r.labels | default dict) -}}
{{- $annotations := merge (dict "summary" ($r.summary | default $name)) ($r.annotations | default dict) -}}
{{- $rule := dict "alert" $name "expr" $r.expr "for" (toString ($r.for | default "0s")) "labels" $labels "annotations" $annotations -}}
{{- with $r.keepFiringFor -}}{{- $_ := set $rule "keep_firing_for" (toString .) -}}{{- end -}}
{{- $rules = append $rules $rule -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- if and $rules (dig "enabled" true .spec) -}}
{{- $out := dict "name" .group "rules" $rules -}}
{{- with .spec.interval -}}{{- $_ := set $out "interval" (toString .) -}}{{- end -}}
{{- toJson (list $out) -}}
{{- else -}}
[]
{{- end -}}
{{- end -}}

{{- define "pleme-lib.plexo.contract" -}}
{{- $ctx := .context -}}
{{- $t := .tie -}}
{{- $service := toString .service -}}
{{- $plan := include "pleme-lib.plexo.plan" $ctx | fromJson -}}
{{- $root := toString (($t.bus | default dict).subjectRoot | default "") -}}
{{- $id := include "pleme-lib.plexo.id" $service -}}
{{- $streams := dict -}}
{{- range $name, $spec := ($t.streams | default dict) -}}
{{- $_ := set $streams $name (merge (deepCopy ($spec | default dict)) (dict "subjects" (list (printf "%s.>" $root)) "retention" "limits" "storage" "file" "maxAge" "72h" "maxBytes" "256MB")) -}}
{{- if and (not $root) (not ($spec | default dict).subjects) -}}
{{- fail (printf "plexo.streams.%s: needs subjects, or plexo.bus.subjectRoot to hold every subject under it" $name) -}}
{{- end -}}
{{- end -}}
{{- $consumers := deepCopy ($t.consumers | default dict) -}}
{{- $sources := dict (printf "%s_tie_metrics" $id) (dict "type" "static_metrics" "namespace" "plexo" "metrics" (list (dict "name" "tie" "kind" "absolute" "value" (dict "gauge" (dict "value" 1.0)) "tags" (dict "service" $service)))) -}}
{{- $transforms := dict -}}
{{- $logSinks := dict -}}
{{- $historySinks := dict -}}
{{- $tables := dict -}}
{{- $conserveLogs := list -}}
{{- $conserveHistory := list -}}
{{- range $name, $c := ($t.carry | default dict) -}}
{{- if dig "enabled" true $c -}}
{{- $where := printf "plexo.carry.%s" $name -}}
{{- if not (regexMatch "^[a-z][a-z0-9-]*$" $name) -}}
{{- fail (printf "%s: a carry is named with lowercase letters, digits and -" $where) -}}
{{- end -}}
{{- $subject := toString ($c.subject | default (ternary "" (printf "%s.>" $root) (empty $root))) -}}
{{- if not $subject -}}
{{- fail (printf "%s: needs subject, or plexo.bus.subjectRoot to take every subject under it" $where) -}}
{{- end -}}
{{- $stream := toString ($c.stream | default "") -}}
{{- $key := printf "%s_%s" $id (include "pleme-lib.plexo.id" $name) -}}
{{- $durable := printf "%s-%s" $service $name -}}
{{- $source := dict "type" "nats" "url" "${PLEXO_BUS_URL}" "auth" (dict "strategy" "user_password" "user_password" (dict "user" "${PLEXO_BUS_USER}" "password" "${PLEXO_BUS_PASSWORD}")) "connection_name" $durable "subject" $subject "subject_key_field" "subject" "decoding" (dict "codec" "bytes") -}}
{{- if $stream -}}
{{- $_ := set $source "jetstream" (dict "stream" $stream "consumer" $durable) -}}
{{- $ofStream := index $consumers $stream | default dict -}}
{{- $_ := set $ofStream $durable (merge (dict "filterSubject" $subject "ackPolicy" "explicit" "maxDeliver" -1) ($c.consumer | default dict) (dict "ackWait" "60s" "deliverPolicy" "all" "maxAckPending" 1000)) -}}
{{- $_ := set $consumers $stream $ofStream -}}
{{- end -}}
{{- $_ := set $sources $key $source -}}
{{- $event := printf "%s_event" $key -}}
{{- $_ := set $transforms $event (dict "type" "remap" "inputs" (list $key) "source" (include "pleme-lib.plexo.vrl.event" (dict "timeField" $c.timeField "service" $service "carry" $name "stream" $stream))) -}}
{{- $b := $c.buffer | default dict -}}
{{- $buffer := dict "type" "disk" "max_size" (int64 (include "pleme-lib.plexo.quantity" ($b.maxBytes | default "256M")) | add 32) "when_full" "block" -}}
{{- if eq (toString ($b.type | default "disk")) "memory" -}}
{{- $buffer = dict "type" "memory" "max_events" (int ($b.maxEvents | default 1000)) "when_full" "block" -}}
{{- end -}}
{{- $logs := $c.logs | default dict -}}
{{- $logsOn := dig "enabled" true $logs -}}
{{- if $logsOn -}}
{{- $fields := concat (list "plexo.service" "plexo.carry") ($logs.streamFields | default list) -}}
{{- $_ := set $transforms (printf "%s_logs" $key) (dict "type" "remap" "inputs" (list $event) "source" (include "pleme-lib.plexo.vrl.logs" (dict "messageField" $c.messageField))) -}}
{{- $_ := set $logSinks (printf "%s_logs_out" $key) (dict "type" "http" "inputs" (list (printf "%s_logs" $key)) "uri" (printf "${PLEXO_LOGS_URL}/insert/jsonline?_time_field=_time&_msg_field=_msg&_stream_fields=%s" (join "," $fields)) "method" "post" "encoding" (dict "codec" "json") "framing" (dict "method" "newline_delimited") "compression" "gzip" "healthcheck" (dict "enabled" false) "batch" (dict "timeout_secs" 1) "buffer" $buffer) -}}
{{- end -}}
{{- $history := $c.history | default dict -}}
{{- $historyOn := dig "enabled" true $history -}}
{{- $table := toString ($history.table | default $key) -}}
{{- if $historyOn -}}
{{- $_ := set $tables $table (include "pleme-lib.plexo.table" (dict "where" (printf "%s.history" $where) "event" true "name" $table "columns" ($history.columns | default dict) "orderBy" $history.orderBy "ttl" $history.ttl) | fromJsonArray) -}}
{{- $_ := set $transforms (printf "%s_history" $key) (dict "type" "remap" "inputs" (list $event) "source" (include "pleme-lib.plexo.vrl.history" (dict "columns" ($history.columns | default dict)))) -}}
{{- $_ := set $historySinks (printf "%s_history_out" $key) (dict "type" "clickhouse" "inputs" (list (printf "%s_history" $key)) "endpoint" "${PLEXO_HISTORY_URL}" "auth" (dict "strategy" "basic" "user" "${PLEXO_HISTORY_USER}" "password" "${PLEXO_HISTORY_PASSWORD}") "database" "plexo" "table" $table "skip_unknown_fields" true "date_time_best_effort" true "compression" "gzip" "healthcheck" (dict "enabled" false) "batch" (dict "timeout_secs" 1) "buffer" $buffer) -}}
{{- end -}}
{{- range $metric, $m := ($c.metrics | default dict) -}}
{{- if dig "enabled" true $m -}}
{{- if not (regexMatch "^[a-z_][a-z0-9_]*$" $metric) -}}
{{- fail (printf "%s.metrics: the metric name %q may hold lowercase letters, digits and _ only" $where $metric) -}}
{{- end -}}
{{- $type := toString ($m.type | default "counter") -}}
{{- if not (has $type (list "counter" "gauge" "histogram" "summary")) -}}
{{- fail (printf "%s.metrics.%s: type %q is not one of counter|gauge|histogram|summary" $where $metric $type) -}}
{{- end -}}
{{- if and (ne $type "counter") (not $m.field) -}}
{{- fail (printf "%s.metrics.%s: a %s needs field, the event field that holds its number" $where $metric $type) -}}
{{- end -}}
{{- $tags := dict "carry" $name "service" $service -}}
{{- range $label, $field := ($m.labels | default dict) -}}
{{- if not (regexMatch "^[a-z_][a-z0-9_]*$" $label) -}}
{{- fail (printf "%s.metrics.%s: the label %q may hold lowercase letters, digits and _ only" $where $metric $label) -}}
{{- end -}}
{{- range $word := list $label (toString $field) -}}
{{- if regexMatch "(?i:(^|[._-])(ids?|uuid|guid|ulid|trace|span|digest|sha)$)|[a-z]I[dD]$" $word -}}
{{- fail (printf "%s.metrics.%s: the label %s takes %q, an identity. Every value opens a new series, so ids stay in logs and history" $where $metric $label (toString $field)) -}}
{{- end -}}
{{- end -}}
{{- $_ := set $tags $label (printf "{{ labels.%s }}" $label) -}}
{{- end -}}
{{- $value := printf "%s_%s_value" $key $metric -}}
{{- $_ := set $transforms $value (dict "type" "remap" "inputs" (list $event) "drop_on_abort" true "drop_on_error" true "source" (include "pleme-lib.plexo.vrl.metric" (dict "field" $m.field "labels" ($m.labels | default dict)))) -}}
{{- $_ := set $transforms (printf "%s_%s_metrics" $key $metric) (dict "type" "log_to_metric" "inputs" (list $value) "metrics" (list (merge (dict "type" $type "field" "value" "name" $metric "tags" $tags) (ternary (dict "increment_by_value" true) dict (eq $type "counter"))))) -}}
{{- end -}}
{{- end -}}
{{- $k := $c.conserve | default dict -}}
{{- if and $stream (dig "enabled" true $k) -}}
{{- $window := toString ($k.window | default "15m") -}}
{{- $lag := toString ($k.lag | default "2m") -}}
{{- $declared := index $streams $stream | default dict -}}
{{- $whole := or (eq $subject ">") (and $declared.subjects (eq (join "," $declared.subjects) $subject)) -}}
{{- $sent := printf "sum(delta_prometheus(plexo_bus_consumer_delivered{stream=%q,consumer=%q}[%s] offset %s))" $stream $durable $window $lag -}}
{{- if $whole -}}{{- $sent = printf "sum(delta_prometheus(plexo_bus_stream_last_sequence{stream=%q}[%s] offset %s))" $stream $window $lag -}}{{- end -}}
{{- $rule := dict "for" (toString ($k.for | default "2m")) "severity" ($k.severity | default "critical") -}}
{{- $tolerance := int ($k.tolerance | default 0) -}}
{{- if $logsOn -}}
{{- $conserveLogs = concat $conserveLogs (include "pleme-lib.plexo.ruleGroup" (dict "group" (printf "plexo-conserve-logs-%s-%s" $service $name) "spec" (dict "rules" (dict "PlexoEventsLostBeforeLogs" (merge (dict "expr" (printf "%s - (sum(increase_pure(plexo_logs_rows{service=%q,carry=%q}[%s%s])) default 0) > %d" $sent $service $name $window $lag $tolerance) "labels" (dict "service" $service "carry" $name "stream" $stream) "summary" (printf "{{ $value }} events of %s/%s reached the stream %s and not the log store" $service $name $stream)) $rule)))) | fromJsonArray) -}}
{{- end -}}
{{- if $historyOn -}}
{{- $conserveHistory = concat $conserveHistory (include "pleme-lib.plexo.ruleGroup" (dict "group" (printf "plexo-conserve-history-%s-%s" $service $name) "spec" (dict "rules" (dict "PlexoEventsLostBeforeHistory" (merge (dict "expr" (printf "%s - (sum(increase_pure(plexo_history_rows{table=%q}[%s%s])) default 0) > %d" $sent $table $window $lag $tolerance) "labels" (dict "service" $service "carry" $name "stream" $stream) "summary" (printf "{{ $value }} events of %s/%s reached the stream %s and not the history store" $service $name $stream)) $rule)))) | fromJsonArray) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- range $table, $spec := ($t.tables | default dict) -}}
{{- if dig "enabled" true $spec -}}
{{- $_ := set $tables $table (include "pleme-lib.plexo.table" (dict "where" (printf "plexo.tables.%s" $table) "event" false "name" $table "columns" $spec.columns "orderBy" $spec.orderBy "timeColumn" $spec.timeColumn "ttl" $spec.ttl) | fromJsonArray) -}}
{{- end -}}
{{- end -}}
{{- $files := dict "carry.yaml" (include "pleme-lib.plexo.quoted" (toYaml (dict "sources" $sources "transforms" $transforms))) -}}
{{- if not $transforms -}}{{- $_ := set $files "carry.yaml" (include "pleme-lib.plexo.quoted" (toYaml (dict "sources" $sources))) -}}{{- end -}}
{{- if $logSinks -}}{{- $_ := set $files "logs.yaml" (toYaml (dict "sinks" $logSinks)) -}}{{- end -}}
{{- if $historySinks -}}{{- $_ := set $files "history.yaml" (include "pleme-lib.plexo.quoted" (toYaml (dict "sinks" $historySinks))) -}}{{- end -}}
{{- if $conserveLogs -}}{{- $_ := set $files "conserve-logs.yaml" (toYaml (dict "groups" $conserveLogs)) -}}{{- end -}}
{{- if $conserveHistory -}}{{- $_ := set $files "conserve-history.yaml" (toYaml (dict "groups" $conserveHistory)) -}}{{- end -}}
{{- if $tables -}}
{{- $scripts := list (dict "@table" (printf "%s_plexo" $id) "query" "CREATE DATABASE IF NOT EXISTS plexo") -}}
{{- range $table, $queries := $tables -}}
{{- range $i, $query := $queries -}}{{- $scripts = append $scripts (dict "@table" (printf "%s_%d" $table $i) "query" $query) -}}{{- end -}}
{{- end -}}
{{- $_ := set $files "tables.yaml" (toYaml (dict "startup_scripts" (dict "scripts" $scripts))) -}}
{{- end -}}
{{- $groups := list -}}
{{- range $group, $spec := ($t.rules | default dict) -}}
{{- $groups = concat $groups (include "pleme-lib.plexo.ruleGroup" (dict "group" $group "spec" $spec) | fromJsonArray) -}}
{{- end -}}
{{- if $groups -}}{{- $_ := set $files "rules.yaml" (toYaml (dict "groups" $groups)) -}}{{- end -}}
{{- $jobs := list -}}
{{- range $job, $s := ($t.scrape | default dict) -}}
{{- if dig "enabled" true $s -}}
{{- $targets := $s.targets | default list -}}
{{- if $s.port -}}
{{- $dial := ternary $plan.parts.logs.dial (printf "%s.%s.svc" $service $ctx.Release.Namespace) (eq $plan.runtime "native") -}}
{{- $targets = append $targets (printf "%s:%d" $dial (int $s.port)) -}}
{{- end -}}
{{- if not $targets -}}{{- fail (printf "plexo.scrape.%s: needs port, or targets as host:port" $job) -}}{{- end -}}
{{- $entry := dict "job_name" $job "metrics_path" ($s.path | default "/metrics") "static_configs" (list (dict "targets" $targets)) -}}
{{- with $s.interval -}}{{- $_ := set $entry "scrape_interval" (toString .) -}}{{- end -}}
{{- with $s.seriesLimit -}}{{- $_ := set $entry "series_limit" (int .) -}}{{- end -}}
{{- $jobs = append $jobs $entry -}}
{{- end -}}
{{- end -}}
{{- if $jobs -}}{{- $_ := set $files "scrape.yaml" (toYaml $jobs) -}}{{- end -}}
{{- if or $streams $consumers -}}
{{- $js := dict "Values" (dict "jetstream" (dict "streams" $streams "consumers" $consumers)) -}}
{{- include "pleme-lib.jetstream.validate" $js -}}
{{- $_ := set $files "bus.json" (toPrettyJson (include "pleme-lib.jetstream.specData" $js | fromYaml)) -}}
{{- end -}}
{{- toJson $files -}}
{{- end -}}

{{- define "pleme-lib.plexo.service" -}}
{{- toString ((.Values.plexo | default dict).service | default (include "pleme-lib.fullname" .)) -}}
{{- end -}}

{{- define "pleme-lib.plexo.tie" -}}
{{- $service := .service -}}
{{- if not (regexMatch "^[a-z0-9]([a-z0-9-]*[a-z0-9])?$" $service) -}}
{{- fail (printf "pleme-lib.plexo: the service %q must be lowercase letters, digits and -" $service) -}}
{{- end -}}
{{- $plan := include "pleme-lib.plexo.plan" .context | fromJson -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $service }}-plexo
  namespace: {{ $plan.namespace }}
  labels:
    {{- include "pleme-lib.labels" .context | nindent 4 }}
    pleme.io/plexo-tie: {{ $service | quote }}
data:
  {{- range $name, $body := include "pleme-lib.plexo.contract" . | fromJson }}
  {{ $name }}: |
    {{- $body | nindent 4 }}
  {{- end }}
{{- end -}}

{{- define "pleme-lib.plexo.files.script" -}}
umask 077
mkdir -p "$PLEXO_FILES" "$PLEXO_FILES/config.d"
for f in "$PLEXO_FILES"/* "$PLEXO_FILES"/config.d/*; do
  if [ -f "$f" ]; then : > "$f"; fi
done
{{- if .native }}
i=0
while [ "$i" -lt "$PLEXO_COUNT" ]; do
  eval "path=\$PLEXO_PATH_$i body=\$PLEXO_BODY_$i"
  printf '%s' "$body" > "$PLEXO_FILES/$path"
  i=$((i+1))
done
{{- else }}
cp -R /plexo-files/. "$PLEXO_FILES/"
{{- end }}
{{- with .prepare }}
{{ . }}
{{- end }}
{{- end -}}

{{- define "pleme-lib.plexo.hardened" -}}
allowPrivilegeEscalation: false
capabilities:
  drop:
    - ALL
readOnlyRootFilesystem: true
{{- end -}}

{{- define "pleme-lib.plexo.files.init" -}}
- name: files
  {{- if .native }}
  image: {{ printf "nix:%s" .tools }}
  command: [{{ printf "%s/bin/bash" .tools | quote }}, "-ec"]
  {{- else }}
  image: {{ .image | quote }}
  command: ["/bin/sh", "-ec"]
  {{- end }}
  args:
    - |
      {{- include "pleme-lib.plexo.files.script" (dict "native" .native "prepare" .prepare) | nindent 6 }}
  env:
    - name: PLEXO_FILES
      value: {{ .paths.files | quote }}
    - name: PLEXO_WORK
      value: {{ ternary .paths.state "/tmp" .native | quote }}
    - name: HOME
      value: {{ ternary .paths.state "/tmp" .native | quote }}
    {{- if .native }}
    - name: PATH
      value: {{ printf "%s/bin:%s/bin" .tools .closure | quote }}
    - name: PLEXO_TOOLS
      value: {{ .tools | quote }}
    - name: PLEXO_COUNT
      value: {{ len .files | quote }}
    {{- range $i, $f := .files }}
    - name: PLEXO_PATH_{{ $i }}
      value: {{ $f.path | quote }}
    - name: PLEXO_BODY_{{ $i }}
      valueFrom:
        configMapKeyRef:
          name: {{ $f.name }}
          key: {{ $f.key }}
          optional: {{ $f.optional }}
    {{- end }}
    {{- end }}
    {{- with .prepareEnv }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- if not .native }}
  securityContext:
    {{- .securityContext | default (include "pleme-lib.plexo.hardened" . | fromYaml) | toYaml | nindent 4 }}
  {{- end }}
  volumeMounts:
    - name: state
      mountPath: {{ .paths.state }}
    {{- if not .native }}
    - name: source
      mountPath: /plexo-files
      readOnly: true
    - name: files
      mountPath: {{ .paths.files }}
    - name: tmp
      mountPath: /tmp
    {{- end }}
{{- end -}}

{{- define "pleme-lib.plexo.probe" -}}
{{- $plan := include "pleme-lib.plexo.plan" .context | fromJson -}}
{{- $get := dict "path" .path "port" .port -}}
{{- if eq $plan.runtime "native" -}}{{- $_ := set $get "host" (ternary "127.0.0.1" $plan.host (eq $plan.host "0.0.0.0")) -}}{{- end -}}
{{- toJson (dict "readiness" (dict "httpGet" $get "periodSeconds" 10 "timeoutSeconds" 3) "liveness" (dict "httpGet" $get "initialDelaySeconds" (.delay | default 30) "periodSeconds" 30 "timeoutSeconds" 5 "failureThreshold" 5)) -}}
{{- end -}}

{{- define "pleme-lib.plexo.paths" -}}
{{- $plan := include "pleme-lib.plexo.plan" .context | fromJson -}}
{{- $runtime := toString (.runtime | default $plan.runtime) -}}
{{- if eq $runtime "native" -}}
{{- $root := toString (.stateRoot | default $plan.stateRoot) -}}
{{- if not (hasPrefix "/" $root) -}}
{{- fail (printf "pleme-lib.plexo: %s runs native, so it needs stateRoot (global.plexo.stateRoot), an absolute host directory that holds its state" .name) -}}
{{- end -}}
{{- $state := printf "%s/%s" (trimSuffix "/" $root) .name -}}
{{- toJson (dict "runtime" $runtime "state" $state "files" (printf "%s/files" $state)) -}}
{{- else -}}
{{- toJson (dict "runtime" $runtime "state" "/var/lib/plexo" "files" "/etc/plexo") -}}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.plexo.program" -}}
{{- $ctx := .context -}}
{{- $p := .program -}}
{{- $name := .name -}}
{{- $part := .part -}}
{{- $plan := include "pleme-lib.plexo.plan" $ctx | fromJson -}}
{{- $paths := include "pleme-lib.plexo.paths" (dict "context" $ctx "name" $name "runtime" $p.runtime "stateRoot" $p.stateRoot) | fromJson -}}
{{- $native := eq $paths.runtime "native" -}}
{{- if not (has $paths.runtime (list "oci" "native")) -}}
{{- fail (printf "pleme-lib.plexo: %s runtime %q is not one of oci|native" $name $paths.runtime) -}}
{{- end -}}
{{- $kind := toString ($p.kind | default "StatefulSet") -}}
{{- if not (has $kind (list "StatefulSet" "Deployment")) -}}
{{- fail (printf "pleme-lib.plexo: %s kind %q is not one of StatefulSet|Deployment" $name $kind) -}}
{{- end -}}
{{- $roles := dict -}}
{{- range $role, $r := $p.roles -}}
{{- if dig "enabled" true ($r | default dict) -}}{{- $_ := set $roles $role ($r | default dict) -}}{{- end -}}
{{- end -}}
{{- if $roles -}}
{{- $image := "" -}}
{{- $closure := "" -}}
{{- if $native -}}
{{- $closure = include "pleme-lib.plexo.closure" (dict "who" $name "key" (.closureKey | default "closure") "closure" ($p.closure | default "")) -}}
{{- $image = printf "nix:%s" $closure -}}
{{- else -}}
{{- $img := $p.image | default dict -}}
{{- if not $img.repository -}}{{- fail (printf "pleme-lib.plexo: %s runs oci, so it needs image.repository" $name) -}}{{- end -}}
{{- $tag := toString ($img.tag | default "") -}}
{{- $image = $img.repository -}}
{{- if hasPrefix "sha256:" $tag -}}{{- $image = printf "%s@%s" $image $tag -}}{{- else if $tag -}}{{- $image = printf "%s:%s" $image $tag -}}{{- end -}}
{{- end -}}
{{- $files := $p.files | default dict -}}
{{- $items := $files.items | default dict -}}
{{- $tied := $files.ties | default list -}}
{{- $hasFiles := or (not (empty $items)) (not (empty $tied)) -}}
{{- $init := and $hasFiles (or $native (not (empty $files.prepare))) -}}
{{- $sum := toJson (dict "items" $items "ties" $tied "prepare" ($files.prepare | default "")) | sha256sum -}}
{{- $selector := dict "app.kubernetes.io/name" $name "app.kubernetes.io/instance" $ctx.Release.Name -}}
{{- $labels := merge (dict "app.kubernetes.io/component" $part) $selector -}}
{{- $busEnv := list -}}
{{- if $p.bus -}}{{- $busEnv = include "pleme-lib.plexo.env" $ctx | fromYamlArray -}}{{- end -}}
{{- $shared := concat $busEnv (include "pleme-lib.plexo.envList" ($p.env | default dict) | fromJsonArray) -}}
{{- if $items }}
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $name }}-files
  namespace: {{ $ctx.Release.Namespace }}
  labels:
    {{- toYaml $labels | nindent 4 }}
data:
  {{- range $file, $body := $items }}
  {{ $file | replace "/" "_" }}: |
    {{- $body | nindent 4 }}
  {{- end }}
{{- end }}
---
apiVersion: apps/v1
kind: {{ $kind }}
metadata:
  name: {{ $name }}
  namespace: {{ $ctx.Release.Namespace }}
  labels:
    {{- toYaml $labels | nindent 4 }}
  {{- with $p.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  {{- if not $p.rests }}
  replicas: {{ int ($p.replicas | default 1) }}
  {{- end }}
  {{- if eq $kind "StatefulSet" }}
  serviceName: {{ $name }}
  {{- else }}
  strategy:
    type: Recreate
  {{- end }}
  selector:
    matchLabels:
      {{- toYaml $selector | nindent 6 }}
  template:
    metadata:
      labels:
        {{- toYaml $labels | nindent 8 }}
      annotations:
        pleme.io/plexo-files: {{ $sum | quote }}
        {{- with $p.podAnnotations }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
    spec:
      automountServiceAccountToken: false
      {{- with $p.serviceAccountName }}
      serviceAccountName: {{ . }}
      {{- end }}
      {{- with $p.imagePullSecrets }}
      imagePullSecrets:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $p.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $p.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- if not $native }}
      securityContext:
        {{- toYaml ($p.podSecurityContext | default (dict "runAsNonRoot" true "runAsUser" 65532 "runAsGroup" 65532 "fsGroup" 65532 "seccompProfile" (dict "type" "RuntimeDefault"))) | nindent 8 }}
      {{- end }}
      terminationGracePeriodSeconds: {{ int ($p.terminationGracePeriodSeconds | default 30) }}
      {{- if $init }}
      {{- $tools := "" }}
      {{- if $native }}{{- $tools = include "pleme-lib.plexo.closure" (dict "who" $name "key" "global.plexo.tools" "closure" ($p.tools | default $plan.tools)) }}{{- end }}
      initContainers:
        {{- $native_files := list }}
        {{- range $file, $_ := $items }}
        {{- $native_files = append $native_files (dict "path" $file "name" (printf "%s-files" $name) "key" ($file | replace "/" "_") "optional" false) }}
        {{- end }}
        {{- range $tied }}
        {{- $native_files = append $native_files (dict "path" .path "name" .configMap "key" .key "optional" .optional) }}
        {{- end }}
        {{- include "pleme-lib.plexo.files.init" (dict "native" $native "tools" $tools "closure" $closure "image" ($files.prepareImage | default $image) "paths" $paths "files" $native_files "prepare" $files.prepare "prepareEnv" $files.prepareEnv "securityContext" $p.securityContext) | nindent 8 }}
      {{- end }}
      containers:
        {{- range $role, $r := $roles }}
        - name: {{ $role }}
          image: {{ $image | quote }}
          {{- if not $native }}
          imagePullPolicy: {{ ($p.image).pullPolicy | default "IfNotPresent" }}
          {{- end }}
          {{- $command := $r.command | default $p.command | default list }}
          {{- if $native }}
          {{- $command = $command | default (list (toString ($r.program | default $p.program | default $role))) }}
          {{- if not (hasPrefix "/" (first $command)) }}
          {{- $command = prepend (rest $command) (printf "%s/bin/%s" $closure (first $command)) }}
          {{- end }}
          {{- end }}
          {{- with $command }}
          command:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $r.args }}
          args:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with concat $shared (include "pleme-lib.plexo.envList" ($r.env | default dict) | fromJsonArray) }}
          env:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $r.envFrom | default $p.envFrom }}
          envFrom:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $r.ports }}
          ports:
            {{- range $port, $number := . }}
            - name: {{ $port }}
              containerPort: {{ int $number }}
              protocol: TCP
            {{- end }}
          {{- end }}
          {{- with $r.probes }}
          {{- with .startup }}
          startupProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with .readiness }}
          readinessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with .liveness }}
          livenessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- end }}
          {{- with $r.resources | default $p.resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- if not $native }}
          securityContext:
            {{- $p.securityContext | default (include "pleme-lib.plexo.hardened" . | fromYaml) | toYaml | nindent 12 }}
          {{- end }}
          volumeMounts:
            - name: state
              mountPath: {{ $paths.state }}
            {{- if not $native }}
            {{- if $hasFiles }}
            - name: files
              mountPath: {{ $paths.files }}
              readOnly: true
            {{- end }}
            - name: tmp
              mountPath: /tmp
            {{- end }}
            {{- with concat ($p.volumeMounts | default list) ($r.volumeMounts | default list) }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
        {{- end }}
      volumes:
        {{- with $p.volumes }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
        {{- $size := toString (($p.state | default dict).size | default "") }}
        {{- $claim := toString (($p.state | default dict).existingClaim | default "") }}
        {{- if $native }}
        - name: state
          hostPath:
            path: {{ $paths.state }}
            type: DirectoryOrCreate
        {{- else }}
        {{- if $claim }}
        - name: state
          persistentVolumeClaim:
            claimName: {{ $claim }}
        {{- else if not (and $size (eq $kind "StatefulSet")) }}
        - name: state
          emptyDir: {}
        {{- end }}
        - name: tmp
          emptyDir: {}
        {{- if $hasFiles }}
        - name: {{ ternary "source" "files" $init }}
          projected:
            sources:
              {{- if $items }}
              - configMap:
                  name: {{ $name }}-files
                  items:
                    {{- range $file, $_ := $items }}
                    - key: {{ $file | replace "/" "_" }}
                      path: {{ $file }}
                    {{- end }}
              {{- end }}
              {{- range $tied }}
              - configMap:
                  name: {{ .configMap }}
                  optional: {{ .optional }}
                  items:
                    - key: {{ .key }}
                      path: {{ .path }}
              {{- end }}
        {{- if $init }}
        - name: files
          emptyDir: {}
        {{- end }}
        {{- end }}
        {{- end }}
  {{- if and (not $native) $size (not $claim) (eq $kind "StatefulSet") }}
  volumeClaimTemplates:
    - metadata:
        name: state
      spec:
        accessModes: ["ReadWriteOnce"]
        {{- with ($p.state).storageClassName }}
        storageClassName: {{ . }}
        {{- end }}
        resources:
          requests:
            storage: {{ $size }}
  {{- end }}
{{- $ports := dict }}
{{- range $role, $r := $roles }}{{- range $port, $number := ($r.ports | default dict) }}{{- $_ := set $ports $port (int $number) }}{{- end }}{{- end }}
{{- if and $ports (not $native) }}
---
apiVersion: v1
kind: Service
metadata:
  name: {{ $name }}
  namespace: {{ $ctx.Release.Namespace }}
  labels:
    {{- toYaml $labels | nindent 4 }}
spec:
  selector:
    {{- toYaml $selector | nindent 4 }}
  ports:
    {{- range $port, $number := $ports }}
    - name: {{ $port }}
      port: {{ $number }}
      targetPort: {{ $port }}
      protocol: TCP
    {{- end }}
{{- end }}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.plexo.rests" -}}
{{- if (.context.Values.scaleToZero | default dict).enabled -}}
{{- $plan := include "pleme-lib.plexo.plan" .context | fromJson -}}
{{- if eq $plan.runtime "native" -}}
{{- fail (printf "pleme-lib.plexo: %s runs native, where no KEDA scales it, so scaleToZero cannot rest it. Set scaleToZero.enabled to false" .name) -}}
{{- end -}}
true
{{- end -}}
{{- end -}}

{{- define "pleme-lib.plexo.around" -}}
{{- $ctx := .context -}}
{{- $name := .name -}}
{{- $plan := include "pleme-lib.plexo.plan" $ctx | fromJson -}}
{{- $native := eq $plan.runtime "native" -}}
{{- $values := dict "fullnameOverride" $name "nameOverride" $name "image" ($ctx.Values.image | default dict) "global" ($ctx.Values.global | default dict) "networkPolicy" ($ctx.Values.networkPolicy | default (dict "enabled" false)) "scaleToZero" (dict "enabled" false) -}}
{{- if include "pleme-lib.plexo.rests" (dict "context" $ctx "name" $name) -}}
{{- $s := deepCopy $ctx.Values.scaleToZero -}}
{{- $_ := set $s "target" (dict "kind" .kind "name" $name) -}}
{{- if .single -}}
{{- $bounds := $s.bounds | default dict -}}
{{- if gt (int (include "pleme-lib.scaleToZero.num" (list $bounds.max 1))) 1 -}}
{{- fail (printf "pleme-lib.plexo: %s holds its own state, so two copies would split it. scaleToZero.bounds.max is at most 1" $name) -}}
{{- end -}}
{{- $_ := set $s "bounds" (dict "min" (int (include "pleme-lib.scaleToZero.num" (list $bounds.min 0))) "max" 1) -}}
{{- end -}}
{{- $wake := $s.wake | default dict -}}
{{- if hasKey $wake "queue" -}}
{{- $q := $wake.queue | default dict -}}
{{- if not (or $q.url $q.monitoringEndpoint) -}}{{- $_ := set $q "monitoringEndpoint" (regexReplaceAll "^https?://" $plan.parts.bus.monitorUrl "" | trimSuffix "/") -}}{{- end -}}
{{- $_ := set $wake "queue" $q -}}
{{- end -}}
{{- if hasKey $wake "http" -}}
{{- $h := $wake.http | default dict -}}
{{- if not (index $plan.parts .part).told -}}
{{- fail (printf "pleme-lib.plexo: %s wakes on http, and only a call through the KEDA HTTP interceptor wakes it. Set global.plexo.%s.url to the address of the interceptor that callers dial" $name .part) -}}
{{- end -}}
{{- if not (or $h.port $h.portName) -}}{{- $_ := set $h "port" (int .port) -}}{{- end -}}
{{- $_ := set $wake "http" $h -}}
{{- end -}}
{{- $_ := set $s "wake" $wake -}}
{{- $_ := set $values "scaleToZero" $s -}}
{{- end -}}
{{- if and $native ($ctx.Values.networkPolicy | default dict).enabled -}}
{{- fail (printf "pleme-lib.plexo: %s runs native, as a host process no NetworkPolicy selects. Set networkPolicy.enabled to false" $name) -}}
{{- end -}}
{{- $as := dict "Values" $values "Chart" $ctx.Chart "Release" $ctx.Release "Capabilities" $ctx.Capabilities "Template" $ctx.Template -}}
{{- include "pleme-lib.scaleToZero.v1" $as -}}
{{- if not $native -}}{{- include "pleme-lib.networkpolicy.v1" $as -}}{{- end -}}
{{- end -}}

{{- define "pleme-lib.plexo.objects" -}}
{{- range $name, $object := (.Values.objects | default dict) }}
{{- if $object }}
---
{{ toYaml $object }}
{{- end }}
{{- end }}
{{- end -}}

{{- define "pleme-lib.plexo" -}}
{{- $t := .Values.plexo | default dict -}}
{{- if $t.enabled -}}
{{- $service := include "pleme-lib.plexo.service" . }}
---
{{ include "pleme-lib.plexo.tie" (dict "context" . "tie" $t "service" $service) }}
{{- $p := $t.program | default dict }}
{{- if $t.roles }}
{{ include "pleme-lib.plexo.program" (dict "context" . "name" $service "part" "roles" "closureKey" "plexo.program.closure" "program" (merge (dict "roles" $t.roles "bus" true) $p)) }}
{{- end }}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.plexo.tools.script" -}}
nats() { "$PLEXO_TOOLS/bin/nats" "$@"; }
jq() { "$PLEXO_TOOLS/bin/jq" "$@"; }
{{- end -}}

{{- define "pleme-lib.plexo.declare.script" -}}
{{- $tools := ternary (include "pleme-lib.plexo.tools.script" .) "" .native -}}
{{- with $tools }}{{ . }}
{{ end -}}
waited=0
until nats --server "$NATS_URL" account info >/dev/null 2>&1; do
  waited=$((waited+1))
  if [ "$waited" -ge "$SERVER_WAIT_SECONDS" ]; then
    echo "plexo: gave up waiting for the bus" >&2
    exit 1
  fi
  sleep 1
done
specs="$PLEXO_WORK/specs"
mkdir -p "$specs"
cat > "$PLEXO_WORK/declare.sh" <<'PLEXO_DECLARE'
{{ with $tools }}{{ . }}
{{ end -}}
{{ include "pleme-lib.jetstream-init-script" (dict "configsDir" "\"$PLEXO_WORK/specs\"" "workDir" "\"$PLEXO_WORK\"") }}
PLEXO_DECLARE
for bus in "$PLEXO_FILES"/*.bus.json; do
  if [ ! -s "$bus" ]; then continue; fi
  tie=${bus%.bus.json}
  rm -f "$specs"/*
  for key in $(jq -r 'keys[]' "$bus"); do
    jq -r --arg key "$key" '.[$key]' "$bus" > "$specs/$key"
  done
  if ! {{ ternary "\"$PLEXO_TOOLS/bin/bash\"" "/bin/sh" .native }} -e "$PLEXO_WORK/declare.sh"; then
    echo "plexo: the streams of ${tie##*/} could not be declared, so its events are not carried until the next start. The other ties are carried." >&2
    for file in "$tie.carry.yaml" "$tie.logs.yaml" "$tie.history.yaml"; do : > "$file"; done
  fi
done
{{- end -}}

{{- define "pleme-lib.plexo.check.script" -}}
if ! {{ .ready }} >"$PLEXO_WORK/check.log" 2>&1; then
  cat "$PLEXO_WORK/check.log" >&2
  echo "plexo: the checker does not run, so no file is checked." >&2
  exit 0
fi
for file in {{ .glob }}; do
  if [ ! -s "$file" ]; then continue; fi
  if ! {{ .command }}"$file" >"$PLEXO_WORK/check.log" 2>&1; then
    cat "$PLEXO_WORK/check.log" >&2
    echo "plexo: ${file##*/} was refused and left out. The other files are read." >&2
    : > "$file"
  fi
done
{{- end -}}
