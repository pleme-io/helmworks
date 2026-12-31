{{- define "factory.ociImage" -}}
{{- $i := .image -}}
{{- $i.repository }}{{ with $i.tag }}:{{ . }}{{ end }}{{ with $i.digest }}@{{ . }}{{ end }}
{{- end }}

{{- define "factory.ociValues" -}}
{{- $p := .program -}}
{{- $o := $p.oci -}}
{{- $image := dict "repository" $o.image.repository "tag" ($o.image.tag | default "latest") -}}
{{- if $o.image.digest -}}
{{- $image = dict "repository" (include "factory.ociImage" $o) -}}
{{- end -}}
{{- $envFrom := list -}}
{{- with ($o.config | default dict).configMap -}}
{{- $envFrom = append $envFrom (dict "configMapRef" (dict "name" .)) -}}
{{- end -}}
{{- with ($o.config | default dict).secret -}}
{{- $envFrom = append $envFrom (dict "secretRef" (dict "name" .)) -}}
{{- end -}}
{{- $ports := list -}}
{{- range $o.ports -}}
{{- $ports = append $ports (dict "name" .name "containerPort" .containerPort) -}}
{{- end -}}
{{- $health := dict "enabled" false -}}
{{- if or $o.livenessProbe $o.readinessProbe -}}
{{- $health = dict "livenessProbe" ($o.livenessProbe | default $o.readinessProbe) "readinessProbe" ($o.readinessProbe | default $o.livenessProbe) -}}
{{- end -}}
{{- $v := dict "nameOverride" .name "fullnameOverride" .name "image" $image "envFrom" $envFrom "ports" $ports "health" $health "automountServiceAccountToken" false "strategy" (dict "type" "Recreate") -}}
{{- range $k, $val := dict "command" $o.command "args" $o.args "env" .env "resources" $p.resources "schedule" $p.schedule "activeDeadlineSeconds" $p.deadlineSeconds -}}
{{- if $val -}}
{{- $_ := set $v $k $val -}}
{{- end -}}
{{- end -}}
{{- toJson $v -}}
{{- end }}

{{- define "factory.oci" -}}
{{- $p := .program -}}
{{- if not $p.oci }}
{{- fail (printf "programs.%s.oci.image is required under placement.runtime kubernetes-oci" .name) }}
{{- end }}
{{- $root := .root -}}
{{- $release := merge (dict "Namespace" .namespace) (deepCopy $root.Release) -}}
{{- $ctx := dict "Values" (include "factory.ociValues" . | fromJson) "Chart" $root.Chart "Release" $release "Template" $root.Template "Capabilities" $root.Capabilities "Files" $root.Files -}}
{{- if $p.schedule }}
{{ include "pleme-lib.cronjob.v1" $ctx }}
{{- else }}
{{ include "pleme-lib.deployment" $ctx }}
{{- end }}
{{- end }}
