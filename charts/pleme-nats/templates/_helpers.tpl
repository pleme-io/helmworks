{{/*
pleme-nats helpers — delegates name/labels to pleme-lib.
*/}}

{{- define "pleme-nats.name" -}}
{{- include "pleme-lib.name" . }}
{{- end }}

{{- define "pleme-nats.fullname" -}}
{{- include "pleme-lib.fullname" . }}
{{- end }}

{{- define "pleme-nats.labels" -}}
{{- include "pleme-lib.labels" . }}
{{- end }}

{{- define "pleme-nats.selectorLabels" -}}
{{- include "pleme-lib.selectorLabels" . }}
{{- end }}

{{- define "pleme-nats.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "pleme-nats.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
URL the in-cluster client uses to reach this NATS deployment.
Used by tend-throttle / shinryu / vector via Helm value cross-refs.
*/}}
{{- define "pleme-nats.clientUrl" -}}
nats://{{ include "pleme-nats.fullname" . }}.{{ .Release.Namespace }}.svc:{{ .Values.service.ports.client }}
{{- end }}

{{/*
HTTP monitoring endpoint (host:port form, no scheme). KEDA's
nats-jetstream trigger expects this exact shape.
*/}}
{{- define "pleme-nats.monitoringEndpoint" -}}
{{ include "pleme-nats.fullname" . }}.{{ .Release.Namespace }}.svc:{{ .Values.service.ports.monitoring }}
{{- end }}

{{- define "pleme-nats.closure" -}}
{{- $ref := toString . -}}
{{- if not (hasPrefix "nix:/nix/store/" $ref) -}}{{- "" -}}{{- else -}}{{- trimPrefix "nix:" $ref | splitList ":" | first -}}{{- end -}}
{{- end }}

{{- define "pleme-nats.identity" -}}
{{- $context := .context | default dict -}}
{{- if and .written (eq (toString $context.runAsUser) "1000") -}}
{{- $context = omit $context "runAsUser" "runAsGroup" "runAsNonRoot" "fsGroup" -}}
{{- end -}}
{{- if $context -}}{{- toYaml $context -}}{{- end -}}
{{- end }}

{{- define "pleme-nats.plan" -}}
{{- $plan := include "pleme-lib.plexo.plan" . | fromJson -}}
{{- if and .Values.closure (not (hasPrefix "nix:" (toString .Values.image.repository))) (or (eq $plan.runtime "native") (eq (toString .Values.runtime) "native")) -}}
{{- $_ := set .Values.image "repository" (printf "nix:%s" (trimPrefix "nix:" (toString .Values.closure))) -}}
{{- end -}}
{{- if $plan.present -}}
{{- $bus := $plan.parts.bus -}}
{{- $_ := set .Values "runtime" $plan.runtime -}}
{{- $_ := set .Values.server "host" $plan.host -}}
{{- $_ := set .Values.server "port" (int $bus.port) -}}
{{- $_ := set .Values.server "monitoringPort" (int $bus.monitorPort) -}}
{{- $_ := set .Values.service.ports "client" (int $bus.port) -}}
{{- $_ := set .Values.service.ports "monitoring" (int $bus.monitorPort) -}}
{{- if $bus.auth.secretName -}}
{{- $_ := set .Values.server "auth" (mergeOverwrite (deepCopy .Values.server.auth) (dict "enabled" true "source" "secret" "secretName" $bus.auth.secretName "userKey" ($bus.auth.userKey | default "user") "passwordKey" ($bus.auth.passwordKey | default "password"))) -}}
{{- end -}}
{{- if eq $plan.runtime "native" -}}
{{- $paths := include "pleme-lib.plexo.paths" (dict "context" . "name" (include "pleme-nats.fullname" .)) | fromJson -}}
{{- $_ := set .Values "native" (dict "config" "written" "volumeRoot" "" "stateDir" $paths.state "tools" $plan.tools) -}}
{{- $_ := set .Values.server.jetstream "storeDir" (printf "%s/data" $paths.state) -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "pleme-nats.validate" -}}
{{- include "pleme-nats.plan" . -}}
{{- if not (has .Values.runtime (list "oci" "native")) }}
{{- fail (printf "pleme-nats: runtime=%q is not one of oci|native" (toString .Values.runtime)) }}
{{- end }}
{{- $auth := .Values.server.auth }}
{{- $source := toString ($auth.source | default "secret") }}
{{- if not (has $source (list "secret" "file" "include")) }}
{{- fail (printf "pleme-nats: server.auth.source=%q is not one of secret|file|include" $source) }}
{{- end }}
{{- if and $auth.enabled (eq $source "secret") (not $auth.secretName) }}
{{- fail "pleme-nats: server.auth.enabled needs server.auth.secretName, a Secret holding the user and password keys" }}
{{- end }}
{{- if and $auth.enabled (eq $source "include") }}
{{- if not $auth.secretName }}
{{- fail "pleme-nats: server.auth.source include needs server.auth.secretName, a Secret holding a nats authorization fragment (accounts, nkey users, operator and resolver) under server.auth.includeKey" }}
{{- end }}
{{- if ne (toString .Values.runtime) "oci" }}
{{- fail "pleme-nats: server.auth.source include needs runtime oci: the fragment is a mounted Secret" }}
{{- end }}
{{- end }}
{{- include "pleme-nats.validateAccounts" . }}
{{- include "pleme-nats.validateCluster" . }}
{{- if and $auth.enabled (eq $source "file") }}
{{- if not (has (include "pleme-nats.nativeConfigMode" .) (list "file" "written")) }}
{{- fail "pleme-nats: server.auth.source file needs runtime native with native.config file: the include is resolved from the materialized config directory" }}
{{- end }}
{{- if not (hasPrefix "/" (toString $auth.file)) }}
{{- fail "pleme-nats: server.auth.source file needs server.auth.file as an absolute host path to a nats authorization fragment" }}
{{- end }}
{{- end }}
{{- if eq .Values.runtime "native" }}
{{- $mode := toString ((.Values.native | default dict).config | default "file") }}
{{- if not (has $mode (list "file" "flags" "written")) }}
{{- fail (printf "pleme-nats: native.config=%q is not one of file|flags|written" $mode) }}
{{- end }}
{{- if eq $mode "written" }}
{{- if not (hasPrefix "/" (toString (.Values.native | default dict).stateDir)) }}
{{- fail "pleme-nats: native.config written needs native.stateDir, an absolute host directory: an init container writes nats.conf to <stateDir>/files, so no ConfigMap volume is needed" }}
{{- end }}
{{- $_ := include "pleme-lib.plexo.closure" (dict "who" "pleme-nats" "key" "native.tools" "closure" ((.Values.native | default dict).tools | default "")) }}
{{- end }}
{{- if and (eq $mode "file") (not (hasPrefix "/" (toString (.Values.native | default dict).volumeRoot))) }}
{{- fail "pleme-nats: native.config file needs native.volumeRoot, the node's engenho volume area (<engenho dataDir>/volumes) as an absolute path: a native process has no mount namespace, so the ConfigMap is read where engenho writes it" }}
{{- end }}
{{- if not (include "pleme-nats.closure" .Values.image.repository) }}
{{- fail "pleme-nats: runtime native needs image.repository = nix:/nix/store/<nats-server closure>" }}
{{- end }}
{{- if and .Values.exporter.enabled (not (include "pleme-nats.closure" .Values.exporter.image.repository)) }}
{{- fail "pleme-nats: runtime native needs exporter.image.repository = nix:/nix/store/<prometheus-nats-exporter closure>, or exporter.enabled false" }}
{{- end }}
{{- if not (hasPrefix "/" (toString .Values.server.jetstream.storeDir)) }}
{{- fail "pleme-nats: runtime native needs server.jetstream.storeDir as an absolute host path" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "pleme-nats.authEnv" -}}
{{- if and .Values.server.auth.enabled (eq (toString (.Values.server.auth.source | default "secret")) "secret") }}
- name: NATS_USER
  valueFrom:
    secretKeyRef:
      name: {{ .Values.server.auth.secretName }}
      key: {{ .Values.server.auth.userKey }}
- name: NATS_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ .Values.server.auth.secretName }}
      key: {{ .Values.server.auth.passwordKey }}
{{- end }}
{{- end }}

{{- define "pleme-nats.nativeArgs" -}}
{{- $args := list "--addr" (toString .Values.server.host) "--port" (toString .Values.server.port) "--http_port" (toString .Values.server.monitoringPort) "--server_name" "$(POD_NAME)" -}}
{{- if .Values.server.jetstream.enabled }}
{{- $args = concat $args (list "--jetstream" "--store_dir" (toString .Values.server.jetstream.storeDir)) -}}
{{- end }}
{{- if .Values.server.auth.enabled }}
{{- $args = concat $args (list "--user" "$(NATS_USER)" "--pass" "$(NATS_PASSWORD)") -}}
{{- end }}
{{- toYaml $args }}
{{- end }}

{{- define "pleme-nats.nativeConfigMode" -}}
{{- if eq .Values.runtime "native" -}}
{{- toString ((.Values.native | default dict).config | default "file") -}}
{{- else -}}
oci
{{- end -}}
{{- end }}

{{- define "pleme-nats.configDir" -}}
{{- if eq (include "pleme-nats.nativeConfigMode" .) "file" -}}
{{- printf "%s/%s_%s-0/config" (trimSuffix "/" (toString .Values.native.volumeRoot)) .Release.Namespace (include "pleme-nats.fullname" .) -}}
{{- else if eq (include "pleme-nats.nativeConfigMode" .) "written" -}}
{{- printf "%s/files" (trimSuffix "/" (toString .Values.native.stateDir)) -}}
{{- else -}}
/etc/nats
{{- end -}}
{{- end }}

{{- define "pleme-nats.authInclude" -}}
{{- $depth := len (compact (splitList "/" (include "pleme-nats.configDir" .))) -}}
{{- printf "%s%s" (repeat $depth "../") (trimPrefix "/" (toString .Values.server.auth.file)) -}}
{{- end }}

{{- define "pleme-nats.clustered" -}}
{{- if (.Values.cluster).enabled -}}true{{- end -}}
{{- end }}

{{- define "pleme-nats.clusterServiceName" -}}
{{- printf "%s-cluster" (include "pleme-nats.fullname" .) -}}
{{- end }}

{{- define "pleme-nats.clusterName" -}}
{{- .Values.cluster.name | default (include "pleme-nats.fullname" .) -}}
{{- end }}

{{- define "pleme-nats.routes" -}}
{{- $fullname := include "pleme-nats.fullname" . -}}
{{- $svc := include "pleme-nats.clusterServiceName" . -}}
{{- $routes := list -}}
{{- range $i := until (int .Values.replicaCount) -}}
{{- $routes = append $routes (printf "nats://%s-%d.%s.%s.svc:%d" $fullname $i $svc $.Release.Namespace (int $.Values.cluster.port)) -}}
{{- end -}}
{{- toJson $routes -}}
{{- end }}

{{- define "pleme-nats.validateCluster" -}}
{{- $replicas := int .Values.replicaCount -}}
{{- if .Values.server.clusterEnabled }}
{{- fail "pleme-nats: server.clusterEnabled is superseded and renders nothing. Set cluster.enabled true with an odd replicaCount >= 3." }}
{{- end }}
{{- if and (gt $replicas 1) (not (include "pleme-nats.clustered" .)) }}
{{- fail (printf "pleme-nats: replicaCount %d needs cluster.enabled true. Without the cluster block each replica is an independent standalone broker with its own JetStream store behind one Service, and a producer and its consumer can land on different brokers with no error." $replicas) }}
{{- end }}
{{- if include "pleme-nats.clustered" . }}
{{- if or (lt $replicas 3) (eq (mod $replicas 2) 0) }}
{{- fail (printf "pleme-nats: cluster.enabled needs an odd replicaCount >= 3 (got %d): JetStream raft keeps a quorum only with a strict majority" $replicas) }}
{{- end }}
{{- if ne (toString .Values.runtime) "oci" }}
{{- fail "pleme-nats: cluster.enabled needs runtime oci" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "pleme-nats.accountEnvName" -}}
{{- printf "NATS_ACCOUNT_%s_%d" (regexReplaceAll "[^A-Z0-9]" (upper .account) "_") (int .index) -}}
{{- end }}

{{- define "pleme-nats.validateAccounts" -}}
{{- $accounts := .Values.server.accounts | default dict -}}
{{- if and $accounts (eq (include "pleme-nats.nativeConfigMode" .) "flags") }}
{{- fail "pleme-nats: server.accounts needs nats.conf; native.config flags reads none" }}
{{- end }}
{{- range $name, $acct := $accounts }}
{{- range $i, $u := ($acct.users | default list) }}
{{- if $u.nkey }}
{{- if not (regexMatch "^U[A-Z2-7]{55}$" (toString $u.nkey)) }}
{{- fail (printf "pleme-nats: server.accounts.%s.users[%d].nkey must be a public user nkey (U followed by 55 base32 characters); a seed never belongs in values" $name $i) }}
{{- end }}
{{- else if not (and $u.user ($u.passwordSecret).name ($u.passwordSecret).key) }}
{{- fail (printf "pleme-nats: server.accounts.%s.users[%d] needs nkey, or user with passwordSecret.name and passwordSecret.key" $name $i) }}
{{- end }}
{{- end }}
{{- end }}
{{- with .Values.server.systemAccount }}
{{- if not (hasKey $accounts .) }}
{{- fail (printf "pleme-nats: server.systemAccount %q is not a key of server.accounts" .) }}
{{- end }}
{{- end }}
{{- include "pleme-nats.validatePermissions" . }}
{{- end }}

{{- define "pleme-nats.validatePermissions" -}}
{{- $perms := .Values.server.permissions | default dict -}}
{{- if $perms.enabled }}
{{- $roles := $perms.roles | default dict -}}
{{- range $rname, $role := $roles }}
{{- $kind := toString $role.kind }}
{{- if not (has $kind (list "producer" "sink" "observer" "admin")) }}
{{- fail (printf "pleme-nats: server.permissions.roles.%s.kind %q is not one of producer|sink|observer|admin" $rname $kind) }}
{{- end }}
{{- if ne $kind "admin" }}
{{- if not (regexMatch "^[^.*>/\\\\\\s]+$" (toString ($role.stream | default ""))) }}
{{- fail (printf "pleme-nats: server.permissions.roles.%s needs stream, a JetStream stream name" $rname) }}
{{- end }}
{{- end }}
{{- if eq $kind "producer" }}
{{- if not $role.subjects }}
{{- fail (printf "pleme-nats: server.permissions.roles.%s (producer) needs subjects to publish to" $rname) }}
{{- end }}
{{- range $subject := $role.subjects }}
{{- if or (has (toString $subject) (list ">" "*" "*.>")) (hasPrefix "$" (toString $subject)) (hasPrefix "_INBOX" (toString $subject)) }}
{{- fail (printf "pleme-nats: server.permissions.roles.%s (producer) subject %q reaches the system, JetStream API or inbox subjects; a producer publishes only to its stream's subjects" $rname (toString $subject)) }}
{{- end }}
{{- end }}
{{- end }}
{{- if eq $kind "sink" }}
{{- if not $role.durables }}
{{- fail (printf "pleme-nats: server.permissions.roles.%s (sink) needs durables, the consumers it pulls from" $rname) }}
{{- end }}
{{- range $durable := $role.durables }}
{{- if not (regexMatch "^[^.*>/\\\\\\s]+$" (toString $durable)) }}
{{- fail (printf "pleme-nats: server.permissions.roles.%s (sink) durable %q may not contain '.', '*', '>', '/', '\\' or whitespace" $rname (toString $durable)) }}
{{- end }}
{{- end }}
{{- range $bucket := ($role.kvBuckets | default list) }}
{{- if not (regexMatch "^[A-Za-z0-9_-]+$" (toString $bucket)) }}
{{- fail (printf "pleme-nats: server.permissions.roles.%s (sink) kvBucket %q must be a KV bucket name (letters, digits, '-', '_')" $rname (toString $bucket)) }}
{{- end }}
{{- end }}
{{- range $subject := ($role.dlqSubjects | default list) }}
{{- if or (not (regexMatch "^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)*$" (toString $subject))) (hasPrefix "_INBOX" (toString $subject)) }}
{{- fail (printf "pleme-nats: server.permissions.roles.%s (sink) dlqSubject %q must be a literal subject (no wildcard, no $ or _INBOX prefix)" $rname (toString $subject)) }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- range $aname, $acct := (.Values.server.accounts | default dict) }}
{{- if ne $aname (toString $.Values.server.systemAccount) }}
{{- range $i, $u := ($acct.users | default list) }}
{{- if not $u.role }}
{{- fail (printf "pleme-nats: server.permissions.enabled needs a role on server.accounts.%s.users[%d]; a user without one would hold every permission" $aname $i) }}
{{- end }}
{{- if not (hasKey $roles (toString $u.role)) }}
{{- fail (printf "pleme-nats: server.accounts.%s.users[%d].role %q is not a key of server.permissions.roles" $aname $i (toString $u.role)) }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{- define "pleme-nats.subjectList" -}}
{{- $quoted := list -}}
{{- range . }}{{- $quoted = append $quoted (printf "%q" (toString .)) -}}{{- end -}}
[{{ join ", " $quoted }}]
{{- end }}

{{- define "pleme-nats.rolePermissions" -}}
{{- $kind := toString .kind -}}
{{- $stream := toString (.stream | default "") -}}
{{- $sub := list (printf "%s.>" (.inboxPrefix | default "_INBOX")) -}}
{{- $pub := list -}}
{{- if eq $kind "admin" -}}
{{- $pub = list ">" -}}
{{- $sub = list ">" -}}
{{- else -}}
{{- if eq $kind "producer" -}}
{{- $pub = concat $pub .subjects -}}
{{- end -}}
{{- $pub = concat $pub (list "$JS.API.INFO" (printf "$JS.API.STREAM.INFO.%s" $stream)) -}}
{{- if eq $kind "sink" -}}
{{- range $d := .durables -}}
{{- $pub = concat $pub (list (printf "$JS.API.CONSUMER.INFO.%s.%s" $stream $d) (printf "$JS.API.CONSUMER.MSG.NEXT.%s.%s" $stream $d) (printf "$JS.ACK.%s.%s.>" $stream $d)) -}}
{{- if $.createDurables -}}
{{- $pub = concat $pub (list (printf "$JS.API.CONSUMER.CREATE.%s.%s" $stream $d) (printf "$JS.API.CONSUMER.CREATE.%s.%s.>" $stream $d) (printf "$JS.API.CONSUMER.DURABLE.CREATE.%s.%s" $stream $d)) -}}
{{- end -}}
{{- end -}}
{{- if .readMessages -}}
{{- $pub = concat $pub (list (printf "$JS.API.STREAM.MSG.GET.%s" $stream) (printf "$JS.API.DIRECT.GET.%s" $stream) (printf "$JS.API.DIRECT.GET.%s.>" $stream)) -}}
{{- end -}}
{{- range $b := (.kvBuckets | default list) -}}
{{- $pub = concat $pub (list (printf "$KV.%s.>" $b) (printf "$JS.API.STREAM.INFO.KV_%s" $b) (printf "$JS.API.STREAM.MSG.GET.KV_%s" $b) (printf "$JS.API.DIRECT.GET.KV_%s" $b) (printf "$JS.API.DIRECT.GET.KV_%s.>" $b)) -}}
{{- end -}}
{{- $pub = concat $pub (.dlqSubjects | default list) -}}
{{- end -}}
{{- end -}}
{ publish: { allow: {{ include "pleme-nats.subjectList" $pub }} }, subscribe: { allow: {{ include "pleme-nats.subjectList" $sub }} } }
{{- end }}

{{- define "pleme-nats.accountsEnv" -}}
{{- range $name, $acct := (.Values.server.accounts | default dict) }}
{{- range $i, $u := ($acct.users | default list) }}
{{- if not $u.nkey }}
- name: {{ include "pleme-nats.accountEnvName" (dict "account" $name "index" $i) }}
  valueFrom:
    secretKeyRef:
      name: {{ $u.passwordSecret.name }}
      key: {{ $u.passwordSecret.key }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{- define "pleme-nats.accountsConfig" -}}
{{- $limits := dict "maxMemory" "max_mem" "maxFile" "max_file" "maxStreams" "max_streams" "maxConsumers" "max_consumers" "maxAckPending" "max_ack_pending" "maxBytesRequired" "max_bytes_required" -}}
accounts {
{{- range $name, $acct := .Values.server.accounts }}
  {{ $name }}: {
    {{- if hasKey $acct "jetstream" }}
    {{- if and (kindIs "map" $acct.jetstream) $acct.jetstream }}
    jetstream: {
      {{- range $key, $field := $limits }}
      {{- if hasKey $acct.jetstream $key }}
      {{ $field }}: {{ index $acct.jetstream $key }}
      {{- end }}
      {{- end }}
    }
    {{- else if or (kindIs "map" $acct.jetstream) $acct.jetstream }}
    jetstream: enabled
    {{- end }}
    {{- end }}
    users: [
      {{- range $i, $u := ($acct.users | default list) }}
      {{- $perm := "" }}
      {{- if and $.Values.server.permissions.enabled $u.role }}
      {{- $perm = printf ", permissions: %s" (include "pleme-nats.rolePermissions" (index $.Values.server.permissions.roles $u.role)) }}
      {{- end }}
      {{- if $u.nkey }}
      { nkey: {{ $u.nkey }}{{ $perm }} }
      {{- else }}
      { user: {{ $u.user | quote }}, password: ${{ include "pleme-nats.accountEnvName" (dict "account" $name "index" $i) }}{{ $perm }} }
      {{- end }}
      {{- end }}
    ]
  }
{{- end }}
}
{{- with .Values.server.systemAccount }}
system_account: {{ . }}
{{- end }}
{{- end }}
