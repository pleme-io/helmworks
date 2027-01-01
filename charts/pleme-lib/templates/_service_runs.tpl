{{/*
pleme-lib.serviceRuns.v1 -- how a service runs, as one checked declaration.

scaleToZero.v1 renders a scaler object for an autoscaler that stands in the
cluster. This one renders no object: it is for a waker that is a program of the
release itself, where no autoscaler is installed. It reads one declaration,
refuses what cannot work, and gives back YAML in one fixed form, which the
chart writes into the settings of that program.

Args: (dict "name" <service> "service" <declaration>)

  service:
    runs:
      atLeast: 0            0 is the default; above 0 needs `because`
      atMost: 1
      start: 39s            the measured cold start, optional
      sleepsAfter: 15m      needed when atLeast is 0; never below start, for a
                            start costs at least as much as being awake so long
      because: ""
    wakes: [change, clock]  request | line | clock | change; needed when atLeast is 0
    every: 6h               needed with, and only with, the clock
    aside: 6h               how long one broken piece of work may keep it awake;
                            optional, empty is for ever
    advice: {}              a forecast from outside, passed on as it is. Nothing
                            here reads it, so none, an old or an absurd one
                            renders the same runs and wakes
*/}}
{{- define "pleme-lib.serviceRuns.duration" -}}
{{- $where := index . 0 -}}{{- $value := index . 1 -}}
{{- if not (kindIs "string" $value) -}}
{{- fail (printf "%s is %v: it is a duration such as 15m" $where $value) -}}
{{- end -}}
{{- if not (regexMatch "^([1-9][0-9]*(s|m|h))+$" $value) -}}
{{- fail (printf "%s is %q: it is a duration above zero such as 15m" $where $value) -}}
{{- end -}}
{{- $value -}}
{{- end -}}

{{- define "pleme-lib.serviceRuns.seconds" -}}
{{- $sum := 0 -}}
{{- range regexFindAll "[0-9]+[smh]" . -1 -}}
{{- $sum = add $sum (mul (int (trimSuffix "s" (trimSuffix "m" (trimSuffix "h" .)))) (ternary 3600 (ternary 60 1 (hasSuffix "m" .)) (hasSuffix "h" .))) -}}
{{- end -}}
{{- $sum -}}
{{- end -}}

{{- define "pleme-lib.serviceRuns.count" -}}
{{- $where := index . 0 -}}{{- $value := index . 1 -}}
{{- if not (regexMatch "^[0-9]{1,4}$" (toString $value)) -}}
{{- fail (printf "%s is %v: it is a whole number from 0" $where $value) -}}
{{- end -}}
{{- $value -}}
{{- end -}}

{{- define "pleme-lib.serviceRuns.v1" -}}
{{- $name := required "serviceRuns needs a name" .name -}}
{{- $s := .service | default dict -}}
{{- range $k := keys $s | sortAlpha -}}
{{- if not (has $k (list "runs" "wakes" "every" "aside" "advice")) -}}
{{- fail (printf "%s.%s is not known: a service says runs, wakes, every, aside and advice" $name $k) -}}
{{- end -}}
{{- end -}}
{{- $r := $s.runs | default dict -}}
{{- range $k := keys $r | sortAlpha -}}
{{- if not (has $k (list "atLeast" "atMost" "start" "sleepsAfter" "because")) -}}
{{- fail (printf "%s.runs.%s is not known: runs says atLeast, atMost, start, sleepsAfter and because" $name $k) -}}
{{- end -}}
{{- end -}}
{{- $least := int (include "pleme-lib.serviceRuns.count" (list (printf "%s.runs.atLeast" $name) (ternary 0 $r.atLeast (kindIs "invalid" $r.atLeast)))) -}}
{{- $most := int (include "pleme-lib.serviceRuns.count" (list (printf "%s.runs.atMost" $name) (ternary (max 1 $least) $r.atMost (kindIs "invalid" $r.atMost)))) -}}
{{- if or (lt $most 1) (lt $most $least) -}}
{{- fail (printf "%s.runs.atMost is %d: it is at least 1 and not below atLeast, %d" $name $most $least) -}}
{{- end -}}
{{- $wakes := $s.wakes | default list -}}
{{- range $wakes -}}
{{- if not (has . (list "request" "line" "clock" "change")) -}}
{{- fail (printf "%s.wakes names %v: a service is woken by request, line, clock or change" $name .) -}}
{{- end -}}
{{- end -}}
{{- if ne (len $wakes) (len (uniq $wakes)) -}}
{{- fail (printf "%s.wakes names one waker twice" $name) -}}
{{- end -}}
{{- $out := dict "name" $name "atLeast" $least "atMost" $most "wakes" $wakes -}}
{{- $because := $r.because | default "" | trim -}}
{{- if gt $least 0 -}}
{{- if not $because -}}
{{- fail (printf "%s.runs.atLeast is %d and %s.runs.because is empty: what never sleeps says why" $name $least $name) -}}
{{- end -}}
{{- $_ := set $out "because" $because -}}
{{- else -}}
{{- if not $wakes -}}
{{- fail (printf "%s sleeps and nothing wakes it: %s.wakes is empty" $name $name) -}}
{{- end -}}
{{- $sleeps := include "pleme-lib.serviceRuns.duration" (list (printf "%s.runs.sleepsAfter" $name) ($r.sleepsAfter | default "")) -}}
{{- with $r.start -}}
{{- $start := include "pleme-lib.serviceRuns.duration" (list (printf "%s.runs.start" $name) .) -}}
{{- if lt (int (include "pleme-lib.serviceRuns.seconds" $sleeps)) (int (include "pleme-lib.serviceRuns.seconds" $start)) -}}
{{- fail (printf "%s.runs.sleepsAfter is %s, shorter than its start of %s: waking would cost more than staying awake" $name $sleeps $start) -}}
{{- end -}}
{{- $_ := set $out "start" $start -}}
{{- end -}}
{{- $_ := set $out "sleepsAfter" $sleeps -}}
{{- end -}}
{{- if ne (has "clock" $wakes) (not (empty $s.every)) -}}
{{- fail (printf "%s.every and the clock in %s.wakes go together" $name $name) -}}
{{- end -}}
{{- with $s.every -}}
{{- $_ := set $out "every" (include "pleme-lib.serviceRuns.duration" (list (printf "%s.every" $name) .)) -}}
{{- end -}}
{{- with $s.aside -}}
{{- $_ := set $out "aside" (include "pleme-lib.serviceRuns.duration" (list (printf "%s.aside" $name) .)) -}}
{{- end -}}
{{- with $s.advice -}}
{{- $_ := set $out "advice" . -}}
{{- end -}}
{{- toYaml $out -}}
{{- end -}}

{{/*
pleme-lib.serviceRuns.rights.v1 -- what such a waker may do: read and set the
size of exactly the workloads it is named for, in one namespace. Nothing for
the whole cluster.

Args: (dict "name" <object name> "namespace" <ns>
            "account" (dict "name" <sa> "namespace" <ns>)
            "workloads" (list (dict "kind" "Deployment" "name" <name>) ...))
*/}}
{{- define "pleme-lib.serviceRuns.rights.v1" -}}
{{- $name := required "serviceRuns.rights needs a name" .name -}}
{{- $namespace := required "serviceRuns.rights needs a namespace: it grants nothing for the whole cluster" .namespace -}}
{{- $account := required "serviceRuns.rights needs an account" .account -}}
{{- $named := dict "Deployment" list "StatefulSet" list -}}
{{- range .workloads -}}
{{- if not (hasKey $named (toString .kind)) -}}
{{- fail (printf "serviceRuns.rights: %v is no Deployment and no StatefulSet" .kind) -}}
{{- end -}}
{{- $_ := set $named .kind (append (get $named .kind) (required "serviceRuns.rights: a workload has no name" .name)) -}}
{{- end -}}
{{- if not .workloads -}}
{{- fail "serviceRuns.rights names no workload: an empty list of names would grant every one" -}}
{{- end -}}
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: {{ $name }}
  namespace: {{ $namespace }}
rules:
  {{- range $kind, $plural := dict "Deployment" "deployments" "StatefulSet" "statefulsets" }}
  {{- with get $named $kind }}
  - apiGroups: [apps]
    resources: [{{ $plural }}/scale]
    resourceNames: {{ toJson (uniq .) }}
    verbs: [get, update]
  {{- end }}
  {{- end }}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: {{ $name }}
  namespace: {{ $namespace }}
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: {{ $name }}
subjects:
  - kind: ServiceAccount
    name: {{ $account.name }}
    namespace: {{ $account.namespace }}
{{- end -}}
