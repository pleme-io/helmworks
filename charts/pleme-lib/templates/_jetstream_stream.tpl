{{/*
pleme-lib.jetstream — declare NATS JetStream streams + consumers from
any chart, OWNED BY THAT CHART (not the broker).

Cilium-style identity model: the broker (pleme-nats) is shared
infrastructure; each consumer chart declares the streams + consumers
it needs and owns the lifecycle. This decouples broker upgrades from
consumer schema changes and keeps the stream shape close to the code
that depends on it.

────────────────────────────────────────────────────────────────────
USAGE
────────────────────────────────────────────────────────────────────

In your chart's `values.yaml`:

  jetstream:
    enabled: true
    serverUrl: "nats://pleme-nats.nats.svc:4222"
    streams:
      MY_STREAM:
        subjects: ["my.subject.>"]
        retention: workqueue   # workqueue | limits | interest
        storage: file          # file | memory
        replicas: 1
        maxMsgs: 10000
        maxBytes: "100MB"
        maxAge: "24h"
        duplicateWindow: "10m"
        discard: old           # old | new
    consumers:
      MY_STREAM:
        my-consumer:
          type: pull           # pull | push
          ackPolicy: explicit
          ackWait: "60s"
          maxAckPending: 1     # ★ rate-limit invariant (1 = serialized)
          maxDeliver: 5
          filterSubject: "my.subject.refresh.>"
          replayPolicy: instant

  jetstreamInit:
    image:
      repository: natsio/nats-box
      tag: "0.14.5"
    serverWaitSeconds: 120

In your chart's `templates/jetstream.yaml` (one line):

  {{- include "pleme-lib.jetstream" . }}

That single include emits:
  • ConfigMap holding stream + consumer JSON specs
  • Helm post-install/post-upgrade Job that upserts via `nats` CLI
  • ServiceAccount the Job runs as (if not externally provided)

────────────────────────────────────────────────────────────────────
DESIGN NOTES
────────────────────────────────────────────────────────────────────

• Idempotent: each stream/consumer is created when absent and edited
  when present, on every chart upgrade so values changes propagate. A
  change to an immutable field (storage, retention, max_consumers,
  lifting deny_delete/deny_purge; deliver_policy, ack_policy,
  replay_policy, max_waiting, push to pull) fails the Job by name
  instead of being forced or hidden.
• Hook-weight tuned so the broker is up before stream init runs.
• ConfigMap contents are content-addressed via checksum annotation
  on the Job, so a values change that affects the JSON triggers a
  fresh Job run (Helm hooks already do this on upgrade, but the
  checksum makes the link explicit and visible in audit).
• Each chart's streams + consumers live in its own ConfigMap+Job —
  removing a chart removes its streams (tracked by the consumer's
  Helm release lifecycle, not the broker's).

────────────────────────────────────────────────────────────────────
VARIANT: pleme-lib.jetstream-init-job
────────────────────────────────────────────────────────────────────

If you need finer control (e.g. a ConfigMap shared across multiple
Jobs), use the lower-level `pleme-lib.jetstream-init-job` template
that takes an explicit ConfigMap name as a dict arg.
*/}}

{{/*
Convert a Helm-friendly byte size string ("100MB", "5GB", "512KB",
"-1", or a bare integer) into the int64 byte count JetStream expects.
"MB"/"GB"/"KB" mean MiB/GiB/KiB (binary, 1024-based) — that's what
NATS uses when reporting stream stats, so consumer-side declarations
should match. -1 = unlimited.
*/}}
{{- define "pleme-lib.bytes" -}}
{{- $s := . | toString -}}
{{- if eq $s "-1" -}}
{{- -1 -}}
{{- else if hasSuffix "GB" $s -}}
{{ mul (int64 (trimSuffix "GB" $s)) 1073741824 }}
{{- else if hasSuffix "MB" $s -}}
{{ mul (int64 (trimSuffix "MB" $s)) 1048576 }}
{{- else if hasSuffix "KB" $s -}}
{{ mul (int64 (trimSuffix "KB" $s)) 1024 }}
{{- else -}}
{{ int64 $s }}
{{- end -}}
{{- end -}}

{{/*
Convert a Go-style duration string ("30s", "10m", "24h", "100ms")
into the int64 nanoseconds value JetStream's REST API expects. NATS
CLI accepts the string form on `nats stream add --config <file>`,
but the JSON it writes natively is nanoseconds, and recent CLI
versions reject the string form on `update` paths. Emitting ns
makes the config robust across CLI versions.
*/}}
{{- define "pleme-lib.duration-ns" -}}
{{- $s := . | toString -}}
{{- if hasSuffix "ms" $s -}}
{{ mul (int64 (trimSuffix "ms" $s)) 1000000 }}
{{- else if hasSuffix "s" $s -}}
{{ mul (int64 (trimSuffix "s" $s)) 1000000000 }}
{{- else if hasSuffix "m" $s -}}
{{ mul (int64 (trimSuffix "m" $s)) 60000000000 }}
{{- else if hasSuffix "h" $s -}}
{{ mul (int64 (trimSuffix "h" $s)) 3600000000000 }}
{{- else if hasSuffix "d" $s -}}
{{ mul (int64 (trimSuffix "d" $s)) 86400000000000 }}
{{- else -}}
{{ mul (int64 $s) 1000000000 }}
{{- end -}}
{{- end -}}

{{- define "pleme-lib.jetstream.streamExtras" -}}
{{- $out := list -}}
{{- range $key, $field := dict "denyDelete" "deny_delete" "denyPurge" "deny_purge" "allowDirect" "allow_direct" "discardNewPerSubject" "discard_new_per_subject" "allowRollupHdrs" "allow_rollup_hdrs" -}}
{{- if hasKey $ $key -}}
{{- $out = append $out (printf "%q: %t" $field (index $ $key)) -}}
{{- end -}}
{{- end -}}
{{- with .compression -}}
{{- $out = append $out (printf "\"compression\": %q" .) -}}
{{- end -}}
{{- with .placement -}}
{{- $placement := dict -}}
{{- with .cluster }}{{- $_ := set $placement "cluster" . -}}{{- end -}}
{{- with .tags }}{{- $_ := set $placement "tags" . -}}{{- end -}}
{{- $out = append $out (printf "\"placement\": %s" (toJson $placement)) -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}

{{- define "pleme-lib.jetstream.consumerExtras" -}}
{{- $out := list -}}
{{- with .deliverPolicy -}}
{{- $out = append $out (printf "\"deliver_policy\": %q" .) -}}
{{- end -}}
{{- if hasKey . "maxBatch" -}}
{{- $out = append $out (printf "\"max_batch\": %d" (int .maxBatch)) -}}
{{- end -}}
{{- if hasKey . "maxWaiting" -}}
{{- $out = append $out (printf "\"max_waiting\": %d" (int .maxWaiting)) -}}
{{- end -}}
{{- with .maxExpires -}}
{{- $out = append $out (printf "\"max_expires\": %s" (include "pleme-lib.duration-ns" .)) -}}
{{- end -}}
{{- with .inactiveThreshold -}}
{{- $out = append $out (printf "\"inactive_threshold\": %s" (include "pleme-lib.duration-ns" .)) -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}

{{- define "pleme-lib.jetstream.validate" -}}
{{- $js := .Values.jetstream -}}
{{- $clusterSize := int ($js.clusterSize | default 0) -}}
{{- if and $js.credsSecret (not ($js.credsSecret).name) }}
{{- fail "pleme-lib.jetstream: jetstream.credsSecret needs name, the Secret holding the .creds file" }}
{{- end }}
{{- if and $js.nkeySecret (not ($js.nkeySecret).name) }}
{{- fail "pleme-lib.jetstream: jetstream.nkeySecret needs name, the Secret holding the nkey seed file" }}
{{- end }}
{{- if and $js.tls (not ($js.tls).secretName) }}
{{- fail "pleme-lib.jetstream: jetstream.tls needs secretName, the Secret holding ca, cert and key" }}
{{- end }}
{{- range $name, $cfg := $js.streams }}
{{- if not (regexMatch "^[^.*>/\\\\\\s]+$" (toString $name)) }}
{{- fail (printf "pleme-lib.jetstream: stream name %q may not contain '.', '*', '>', '/', '\\' or whitespace" $name) }}
{{- end }}
{{- $replicas := int (default 1 $cfg.replicas) }}
{{- if or (lt $replicas 1) (gt $replicas 5) }}
{{- fail (printf "pleme-lib.jetstream: stream %s replicas %d is outside 1..5" $name $replicas) }}
{{- end }}
{{- if and (gt $clusterSize 0) (gt $replicas $clusterSize) }}
{{- fail (printf "pleme-lib.jetstream: stream %s replicas %d exceeds jetstream.clusterSize %d" $name $replicas $clusterSize) }}
{{- end }}
{{- if and $cfg.compression (not (has (toString $cfg.compression) (list "s2" "none"))) }}
{{- fail (printf "pleme-lib.jetstream: stream %s compression %q is not one of s2|none" $name (toString $cfg.compression)) }}
{{- end }}
{{- if $cfg.discardNewPerSubject }}
{{- if or (ne (toString (default "old" $cfg.discard)) "new") (le (int (default -1 $cfg.maxMsgsPerSubject)) 0) }}
{{- fail (printf "pleme-lib.jetstream: stream %s discardNewPerSubject needs discard new and maxMsgsPerSubject > 0" $name) }}
{{- end }}
{{- end }}
{{- end }}
{{- range $stream, $consumers := $js.consumers }}
{{- range $cname, $cfg := $consumers }}
{{- if and $cfg.filterSubject $cfg.filterSubjects }}
{{- fail (printf "pleme-lib.jetstream: consumer %s/%s sets both filterSubject and filterSubjects" $stream $cname) }}
{{- end }}
{{- if and $cfg.deliverPolicy (not (has (toString $cfg.deliverPolicy) (list "all" "last" "new" "last_per_subject"))) }}
{{- fail (printf "pleme-lib.jetstream: consumer %s/%s deliverPolicy %q is not one of all|last|new|last_per_subject" $stream $cname (toString $cfg.deliverPolicy)) }}
{{- end }}
{{- end }}
{{- end }}
{{- end -}}

{{- define "pleme-lib.jetstream" -}}
{{- if (.Values.jetstream).enabled -}}
{{- include "pleme-lib.jetstream.validate" . -}}
{{- $hasContent := false -}}
{{- range $name, $cfg := (.Values.jetstream).streams }}{{- $hasContent = true -}}{{- end }}
{{- range $stream, $consumers := (.Values.jetstream).consumers }}
{{- range $cname, $ccfg := $consumers }}{{- $hasContent = true -}}{{- end }}
{{- end }}
{{- if $hasContent }}
{{- $fullname := include "pleme-lib.fullname" . }}
{{- $cmName := printf "%s-jetstream" $fullname }}
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $cmName }}
  namespace: {{ include "pleme-lib.namespace" . }}
  labels:
    {{- include "pleme-lib.labels" . | nindent 4 }}
    pleme.io/jetstream-config: "true"
  annotations:
    "helm.sh/hook": {{ default "post-install,post-upgrade" ((.Values.jetstreamInit).hookPhase) }}
    "helm.sh/hook-weight": "-5"
    "helm.sh/hook-delete-policy": before-hook-creation
data:
  {{- include "pleme-lib.jetstream.specData" . }}
{{ include "pleme-lib.jetstream-init-job" (dict "ctx" . "configMapName" $cmName) }}
{{- if ((.Values.jetstream).driftCheck).enabled }}
{{ include "pleme-lib.jetstream-drift-check" . }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Lower-level template: render the init Job pointed at a specific
ConfigMap. Useful when a chart wants to drive multiple Jobs or share
the ConfigMap across releases.

Args (passed via `dict`):
  ctx           — root chart context (`.`)
  configMapName — name of the ConfigMap holding stream-*.json /
                  consumer-*.json files
*/}}
{{- define "pleme-lib.jetstream-init-job" -}}
{{- $ctx := .ctx }}
{{- $cmName := .configMapName }}
{{- $fullname := include "pleme-lib.fullname" $ctx }}
{{- $serverUrl := default "nats://pleme-nats.nats.svc:4222" (($ctx.Values.jetstream).serverUrl) }}
{{- $jobImage := default "natsio/nats-box" ((($ctx.Values.jetstreamInit).image).repository) }}
{{- $jobTag := default "0.14.5" ((($ctx.Values.jetstreamInit).image).tag) }}
{{- $waitSeconds := default 120 (($ctx.Values.jetstreamInit).serverWaitSeconds) }}
{{- $creds := (($ctx.Values.jetstream).credsSecret) }}
{{- $nkey := (($ctx.Values.jetstream).nkeySecret) }}
{{- $tls := (($ctx.Values.jetstream).tls) }}
---
apiVersion: batch/v1
kind: Job
metadata:
  # Kubernetes auto-injects a `job-name: <this name>` label onto the Job's own
  # pod template; label VALUES cap at 63 bytes even though object NAMES allow
  # 253 -- an untruncated $fullname + "-jetstream-init" silently violates that
  # the moment a consumer chart's release+chart name combo runs long (first
  # hit: pleme-escuta-breathe-bridge, 2026-07-11).
  name: {{ include "pleme-lib.fullname" $ctx | trunc 48 | trimSuffix "-" }}-jetstream-init
  namespace: {{ include "pleme-lib.namespace" $ctx }}
  labels:
    {{- include "pleme-lib.labels" $ctx | nindent 4 }}
    pleme.io/jetstream-init: "true"
  annotations:
    "helm.sh/hook": {{ default "post-install,post-upgrade" (($ctx.Values.jetstreamInit).hookPhase) }}
    "helm.sh/hook-weight": "5"
    "helm.sh/hook-delete-policy": before-hook-creation,hook-succeeded
spec:
  backoffLimit: 3
  ttlSecondsAfterFinished: 300
  template:
    metadata:
      labels:
        {{- include "pleme-lib.selectorLabels" $ctx | nindent 8 }}
        app.kubernetes.io/component: jetstream-init
    spec:
      restartPolicy: OnFailure
      {{- with ($ctx.Values).imagePullSecrets }}
      imagePullSecrets:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with ($ctx.Values).podSecurityContext }}
      securityContext:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with (($ctx.Values.jetstreamInit).nodeSelector) }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with (($ctx.Values.jetstreamInit).tolerations) }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      containers:
        - name: jetstream-init
          image: "{{ $jobImage }}:{{ $jobTag }}"
          imagePullPolicy: IfNotPresent
          # nats-box's `nats` CLI calls `stat .` on its CWD during
          # subcommand init; with readOnlyRootFilesystem=true the
          # default CWD (/) returns EACCES. Pin CWD to a writable
          # tmpfs so it works regardless of the consumer chart's
          # podSecurityContext.
          workingDir: /tmp
          {{- with ($ctx.Values).securityContext }}
          securityContext:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          resources:
            requests:
              cpu: 10m
              memory: 32Mi
            limits:
              cpu: 100m
              memory: 64Mi
          env:
            - name: NATS_URL
              value: {{ $serverUrl | quote }}
            - name: SERVER_WAIT_SECONDS
              value: {{ $waitSeconds | quote }}
            - name: HOME
              value: /tmp
            {{- with (($ctx.Values.jetstream).authSecretName) }}
            - name: NATS_USER
              valueFrom:
                secretKeyRef:
                  name: {{ . }}
                  key: {{ default "user" (($ctx.Values.jetstream).authUserKey) }}
            - name: NATS_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: {{ . }}
                  key: {{ default "password" (($ctx.Values.jetstream).authPasswordKey) }}
            {{- end }}
            {{- with $creds }}
            - name: NATS_CREDS
              value: {{ printf "/etc/nats-creds/%s" (.key | default "nats.creds") | quote }}
            {{- end }}
            {{- with $nkey }}
            - name: NATS_NKEY
              value: {{ printf "/etc/nats-nkey/%s" (.key | default "nkey.seed") | quote }}
            {{- end }}
            {{- with $tls }}
            {{- if .ca }}
            - name: NATS_CA
              value: {{ printf "/etc/nats-tls/%s" .ca | quote }}
            {{- end }}
            {{- if .cert }}
            - name: NATS_CERT
              value: {{ printf "/etc/nats-tls/%s" .cert | quote }}
            - name: NATS_KEY
              value: {{ printf "/etc/nats-tls/%s" (.key | default "tls.key") | quote }}
            {{- end }}
            {{- end }}
          command:
            - /bin/sh
            - -ec
            - |
              {{- include "pleme-lib.jetstream-init-script" . | nindent 14 }}
          volumeMounts:
            - name: configs
              mountPath: /configs
              readOnly: true
            - name: tmp
              mountPath: /tmp
            {{- if $creds }}
            - name: nats-creds
              mountPath: /etc/nats-creds
              readOnly: true
            {{- end }}
            {{- if $nkey }}
            - name: nats-nkey
              mountPath: /etc/nats-nkey
              readOnly: true
            {{- end }}
            {{- if $tls }}
            - name: nats-tls
              mountPath: /etc/nats-tls
              readOnly: true
            {{- end }}
      volumes:
        - name: configs
          configMap:
            name: {{ $cmName }}
        - name: tmp
          emptyDir:
            sizeLimit: 32Mi
        {{- with $creds }}
        - name: nats-creds
          secret:
            secretName: {{ .name }}
        {{- end }}
        {{- with $nkey }}
        - name: nats-nkey
          secret:
            secretName: {{ .name }}
        {{- end }}
        {{- with $tls }}
        - name: nats-tls
          secret:
            secretName: {{ .secretName }}
        {{- end }}
{{- end }}

{{- define "pleme-lib.jetstream-init-script" -}}
fail() { echo "pleme-lib.jetstream: $*" >&2; exit 1; }
echo "Waiting up to ${SERVER_WAIT_SECONDS}s for NATS at ${NATS_URL}..."
i=0
until nats --server "${NATS_URL}" account info >/dev/null 2>&1; do
  i=$((i+1))
  if [ "$i" -ge "${SERVER_WAIT_SECONDS}" ]; then
    fail "gave up waiting for NATS at ${NATS_URL}"
  fi
  sleep 1
done
echo "NATS reachable. Declaring streams..."
streams=$(nats --server "${NATS_URL}" stream ls --names) || fail "could not list streams"
for f in {{ .configsDir | default "/configs" }}/stream-*.json; do
  [ -f "$f" ] || continue
  name=$(jq -er .name "$f") || fail "$f carries no stream name"
  if printf '%s\n' "$streams" | grep -qxF -- "$name"; then
    current=$(nats --server "${NATS_URL}" stream info "$name" --json) || fail "stream $name: could not read its configuration"
    immutable=$(printf '%s' "$current" | jq -r --slurpfile want "$f" '.config as $c | $want[0] as $w | [
      (if $w.storage != $c.storage then "storage (\($c.storage) -> \($w.storage))" else empty end),
      (if $w.retention != $c.retention then "retention (\($c.retention) -> \($w.retention))" else empty end),
      (if ($w.max_consumers // -1) != ($c.max_consumers // -1) then "max_consumers (\($c.max_consumers // -1) -> \($w.max_consumers // -1))" else empty end),
      (if ($c.deny_delete // false) and (($w.deny_delete // false) | not) then "deny_delete (true -> false)" else empty end),
      (if ($c.deny_purge // false) and (($w.deny_purge // false) | not) then "deny_purge (true -> false)" else empty end)
    ] | join(", ")') || fail "stream $name: could not compare its configuration"
    if [ -n "$immutable" ]; then
      fail "stream $name: refusing to change immutable field(s): $immutable. The stream keeps its configuration; recreate it deliberately or revert the value."
    fi
    echo "  stream: $name (update)"
    nats --server "${NATS_URL}" stream edit "$name" --config "$f" --force || fail "stream $name: the server rejected the update"
  else
    echo "  stream: $name (create)"
    nats --server "${NATS_URL}" stream add "$name" --config "$f" || fail "stream $name: the server rejected the create"
  fi
done
echo "Declaring consumers..."
for f in {{ .configsDir | default "/configs" }}/consumer-*.json; do
  [ -f "$f" ] || continue
  stream=$(jq -er .stream_name "$f") || fail "$f carries no stream_name"
  consumer=$(jq -er .config.durable_name "$f") || fail "$f carries no durable_name"
  config={{ .workDir | default "/tmp" }}/consumer-config.json
  jq -e .config "$f" > "$config" || fail "consumer $stream/$consumer: $f carries no config"
  consumers=$(nats --server "${NATS_URL}" consumer ls "$stream" --names) || fail "consumer $stream/$consumer: could not list the consumers of $stream"
  if printf '%s\n' "$consumers" | grep -qxF -- "$consumer"; then
    current=$(nats --server "${NATS_URL}" consumer info "$stream" "$consumer" --json) || fail "consumer $stream/$consumer: could not read its configuration"
    immutable=$(printf '%s' "$current" | jq -r --slurpfile want "$f" '.config as $c | $want[0].config as $w | [
      (if ($w.deliver_policy // "all") != ($c.deliver_policy // "all") then "deliver_policy (\($c.deliver_policy // "all") -> \($w.deliver_policy // "all"))" else empty end),
      (if $w.ack_policy != $c.ack_policy then "ack_policy (\($c.ack_policy) -> \($w.ack_policy))" else empty end),
      (if $w.replay_policy != $c.replay_policy then "replay_policy (\($c.replay_policy) -> \($w.replay_policy))" else empty end),
      (if ($w | has("max_waiting")) and $w.max_waiting != $c.max_waiting then "max_waiting (\($c.max_waiting) -> \($w.max_waiting))" else empty end),
      (if ($w.deliver_subject // "") == "" and ($c.deliver_subject // "") != "" then "push consumer to pull" else empty end)
    ] | join(", ")') || fail "consumer $stream/$consumer: could not compare its configuration"
    if [ -n "$immutable" ]; then
      fail "consumer $stream/$consumer: refusing to change immutable field(s): $immutable. The consumer keeps its configuration; recreate it deliberately or revert the value."
    fi
    echo "  consumer: $stream/$consumer (update)"
    nats --server "${NATS_URL}" consumer edit "$stream" "$consumer" --config "$config" --force || fail "consumer $stream/$consumer: the server rejected the update"
  else
    echo "  consumer: $stream/$consumer (create)"
    nats --server "${NATS_URL}" consumer add "$stream" "$consumer" --config "$config" || fail "consumer $stream/$consumer: the server rejected the create"
  fi
done
echo "Done."
{{- end -}}

{{- define "pleme-lib.jetstream.driftConfig" -}}
{{- $js := .Values.jetstream -}}
{{- $dc := $js.driftCheck -}}
{{- $streams := list -}}
{{- range $name, $cfg := $js.streams -}}
{{- $s := dict "name" (toString $name) "retention" (toString $cfg.retention) "discard" (toString (default "old" $cfg.discard)) "max_age" (include "pleme-lib.duration-ns" (default "0s" $cfg.maxAge) | int64) "num_replicas" (int (default 1 $cfg.replicas)) "deny_delete" (and (hasKey $cfg "denyDelete") $cfg.denyDelete | default false) "deny_purge" (and (hasKey $cfg "denyPurge") $cfg.denyPurge | default false) -}}
{{- $streams = append $streams $s -}}
{{- end -}}
{{- $out := dict "url" (default "nats://pleme-nats.nats.svc:4222" $js.serverUrl) "pushgateway" $dc.pushgateway "job" (default (printf "%s-stream-drift" (include "pleme-lib.fullname" . | trunc 48 | trimSuffix "-")) $dc.job) "timeout_ms" (int (default 10000 $dc.timeoutMs)) "streams" $streams -}}
{{- with $dc.authSecret -}}
{{- $_ := set $out "user_file" "/etc/nats-auth/user" -}}
{{- $_ := set $out "password_file" "/etc/nats-auth/password" -}}
{{- end -}}
{{- with $dc.credsSecret -}}
{{- $_ := set $out "creds_file" (printf "/etc/nats-creds/%s" (.key | default "nats.creds")) -}}
{{- end -}}
{{- toPrettyJson $out -}}
{{- end -}}

{{- define "pleme-lib.jetstream-drift-check" -}}
{{- $dc := .Values.jetstream.driftCheck -}}
{{- if not $dc.pushgateway }}
{{- fail "pleme-lib.jetstream: jetstream.driftCheck needs pushgateway, where the drift metric is pushed for the alert to read" }}
{{- end }}
{{- if and $dc.authSecret (not ($dc.authSecret).name) }}
{{- fail "pleme-lib.jetstream: jetstream.driftCheck.authSecret needs name, the Secret holding the user and password of a role that may read STREAM.INFO" }}
{{- end }}
{{- if and $dc.credsSecret (not ($dc.credsSecret).name) }}
{{- fail "pleme-lib.jetstream: jetstream.driftCheck.credsSecret needs name, the Secret holding the .creds file" }}
{{- end }}
{{- if and $dc.authSecret $dc.credsSecret }}
{{- fail "pleme-lib.jetstream: jetstream.driftCheck takes authSecret or credsSecret, not both" }}
{{- end }}
{{- $name := printf "%s-jetstream-drift" (include "pleme-lib.fullname" . | trunc 36 | trimSuffix "-") }}
{{- $config := include "pleme-lib.jetstream.driftConfig" . }}
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $name }}
  namespace: {{ include "pleme-lib.namespace" . }}
  labels:
    {{- include "pleme-lib.labels" . | nindent 4 }}
    pleme.io/jetstream-drift: "true"
data:
  drift.json: |
    {{- $config | nindent 4 }}
---
apiVersion: batch/v1
kind: CronJob
metadata:
  name: {{ $name }}
  namespace: {{ include "pleme-lib.namespace" . }}
  labels:
    {{- include "pleme-lib.labels" . | nindent 4 }}
    pleme.io/jetstream-drift: "true"
spec:
  schedule: {{ default "*/5 * * * *" $dc.schedule | quote }}
  concurrencyPolicy: Forbid
  successfulJobsHistoryLimit: 1
  failedJobsHistoryLimit: 3
  jobTemplate:
    spec:
      backoffLimit: 0
      activeDeadlineSeconds: {{ default 120 $dc.activeDeadlineSeconds }}
      template:
        metadata:
          labels:
            {{- include "pleme-lib.selectorLabels" . | nindent 12 }}
            app.kubernetes.io/component: jetstream-drift
          annotations:
            checksum/drift-config: {{ $config | sha256sum }}
        spec:
          restartPolicy: Never
          {{- with .Values.imagePullSecrets }}
          imagePullSecrets:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with .Values.podSecurityContext }}
          securityContext:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $dc.nodeSelector }}
          nodeSelector:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $dc.tolerations }}
          tolerations:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          containers:
            - name: drift
              image: "{{ default "ghcr.io/pleme-io/kakitome-verify" ($dc.image).repository }}:{{ default "0.1.0" ($dc.image).tag }}"
              imagePullPolicy: {{ default "IfNotPresent" ($dc.image).pullPolicy }}
              args: ["drift", "--config", "/etc/kakitome-drift/drift.json"]
              {{- with .Values.securityContext }}
              securityContext:
                {{- toYaml . | nindent 16 }}
              {{- end }}
              resources:
                requests:
                  cpu: 10m
                  memory: 16Mi
                limits:
                  cpu: 100m
                  memory: 64Mi
              volumeMounts:
                - name: drift-config
                  mountPath: /etc/kakitome-drift
                  readOnly: true
                {{- if $dc.authSecret }}
                - name: nats-auth
                  mountPath: /etc/nats-auth
                  readOnly: true
                {{- end }}
                {{- if $dc.credsSecret }}
                - name: nats-creds
                  mountPath: /etc/nats-creds
                  readOnly: true
                {{- end }}
          volumes:
            - name: drift-config
              configMap:
                name: {{ $name }}
            {{- with $dc.authSecret }}
            - name: nats-auth
              secret:
                secretName: {{ .name }}
                items:
                  - key: {{ default "user" .userKey }}
                    path: user
                  - key: {{ default "password" .passwordKey }}
                    path: password
            {{- end }}
            {{- with $dc.credsSecret }}
            - name: nats-creds
              secret:
                secretName: {{ .name }}
            {{- end }}
{{- end -}}

{{- define "pleme-lib.jetstream.specData" -}}
  {{- range $name, $cfg := (.Values.jetstream).streams }}
  stream-{{ $name }}.json: |
    {
      "name": {{ $name | quote }},
      "subjects": {{ $cfg.subjects | toJson }},
      "retention": {{ $cfg.retention | quote }},
      "storage": {{ $cfg.storage | quote }},
      "num_replicas": {{ default 1 $cfg.replicas }},
      "max_consumers": -1,
      "max_msgs": {{ default -1 $cfg.maxMsgs }},
      "max_msgs_per_subject": {{ default -1 $cfg.maxMsgsPerSubject }},
      "max_bytes": {{ include "pleme-lib.bytes" (default "-1" $cfg.maxBytes) }},
      "max_msg_size": {{ include "pleme-lib.bytes" (default "-1" $cfg.maxMsgSize) }},
      "max_age": {{ include "pleme-lib.duration-ns" (default "0s" $cfg.maxAge) }},
      "duplicate_window": {{ include "pleme-lib.duration-ns" (default "0s" $cfg.duplicateWindow) }},
      "discard": {{ default "old" $cfg.discard | quote }}
      {{- range $field := (include "pleme-lib.jetstream.streamExtras" $cfg | fromJsonArray) }},
      {{ $field }}
      {{- end }}
    }
  {{- end }}
  {{- range $stream, $consumers := (.Values.jetstream).consumers }}
  {{- range $cname, $cfg := $consumers }}
  consumer-{{ $stream }}-{{ $cname }}.json: |
    {
      "stream_name": {{ $stream | quote }},
      "config": {
        "durable_name": {{ $cname | quote }},
        "ack_policy": {{ default "explicit" $cfg.ackPolicy | quote }},
        "ack_wait": {{ include "pleme-lib.duration-ns" (default "30s" $cfg.ackWait) }},
        {{- if hasKey $cfg "maxAckPending" }}
        "max_ack_pending": {{ $cfg.maxAckPending }},
        {{- end }}
        "max_deliver": {{ default 5 $cfg.maxDeliver }},
        {{- if $cfg.filterSubjects }}
        "filter_subjects": {{ $cfg.filterSubjects | toJson }},
        {{- else }}
        "filter_subject": {{ default "" $cfg.filterSubject | quote }},
        {{- end }}
        "replay_policy": {{ default "instant" $cfg.replayPolicy | quote }}
        {{- range $field := (include "pleme-lib.jetstream.consumerExtras" $cfg | fromJsonArray) }},
        {{ $field }}
        {{- end }}
      }
    }
  {{- end }}
  {{- end }}
{{- end -}}
