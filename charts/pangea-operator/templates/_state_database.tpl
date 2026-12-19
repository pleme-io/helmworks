{{- define "pangea-operator.stateDatabase.clusterName" -}}
{{- $sd := .Values.stateDatabase | default dict -}}
{{- $sd.clusterName | default (printf "%s-state" (include "pangea-operator.fullname" .)) | trunc 50 | trimSuffix "-" -}}
{{- end }}

{{- define "pangea-operator.stateDatabase.external" -}}
{{- $sd := .Values.stateDatabase | default dict -}}
{{- if and $sd.enabled (ne ((($sd.external) | default dict).host | default "") "") }}true{{ end -}}
{{- end }}

{{- define "pangea-operator.stateDatabase.postgres" -}}
{{- $sd := .Values.stateDatabase | default dict -}}
{{- $pgWait := ((((.Values.executor).magma).postgres).pgWait) | default dict -}}
{{- if $sd.enabled -}}
{{- if include "pangea-operator.stateDatabase.external" . -}}
{{- $ext := $sd.external -}}
{{- $ref := $ext.secretRef | default dict -}}
{{- if eq ($ref.name | default "") "" -}}
{{- fail "pangea-operator: stateDatabase.external.host is set, so stateDatabase.external.secretRef.name must name the Secret holding its credentials" -}}
{{- end -}}
{{- toYaml (dict "host" $ext.host "port" ($ext.port | default 5432) "database" ($ext.database | default "pangea_state") "auth" "secretRef" "passwordSecretName" $ref.name "userSecretKey" ($ref.userKey | default "username") "passwordSecretKey" ($ref.passwordKey | default "password") "pgWait" $pgWait) -}}
{{- else -}}
{{- $instances := int ($sd.instances | default 1) -}}
{{- if and (not $sd.ha) (ne $instances 1) -}}
{{- fail (printf "pangea-operator: stateDatabase.instances=%d needs stateDatabase.ha=true; without ha the state database runs one instance" $instances) -}}
{{- end -}}
{{- if and $sd.ha (lt $instances 2) -}}
{{- fail (printf "pangea-operator: stateDatabase.ha=true needs stateDatabase.instances >= 2 (got %d)" $instances) -}}
{{- end -}}
{{- $cn := include "pangea-operator.stateDatabase.clusterName" . -}}
{{- toYaml (dict "clusterName" $cn "port" 5432 "database" ($sd.database | default "pangea_state") "auth" "secretRef" "passwordSecretName" (printf "%s-app" $cn) "userSecretKey" "username" "passwordSecretKey" "password" "pgWait" $pgWait) -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "pangea-operator.awsWebIdentity" -}}
{{- $wi := ((.Values.aws).webIdentity) | default dict -}}
{{- $pt := $wi.projectedToken | default dict -}}
{{- if and $pt.enabled (eq ($wi.roleArn | default "") "") -}}
{{- fail "pangea-operator: aws.webIdentity.projectedToken.enabled needs aws.webIdentity.roleArn" -}}
{{- end -}}
{{- if $pt.enabled -}}
{{- $mount := $pt.mountPath | default "/var/run/secrets/eks.amazonaws.com/serviceaccount" -}}
{{- toYaml (dict
    "env" (list
      (dict "name" "AWS_ROLE_ARN" "value" $wi.roleArn)
      (dict "name" "AWS_WEB_IDENTITY_TOKEN_FILE" "value" (printf "%s/token" $mount)))
    "volume" (dict "name" "aws-web-identity-token" "projected" (dict "sources" (list (dict "serviceAccountToken" (dict "audience" ($pt.audience | default "sts.amazonaws.com") "expirationSeconds" (int ($pt.expirationSeconds | default 86400)) "path" "token")))))
    "mount" (dict "name" "aws-web-identity-token" "mountPath" $mount "readOnly" true)) -}}
{{- end -}}
{{- end }}
