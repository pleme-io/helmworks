{{- define "pleme-lib.defaults.v1" -}}
{"alerting.gapFor":"10m","alerting.gapWindow":"1h","alerting.severity":"normal","alerting.silentTicks":3,"alerting.tickSeconds":30,"backoffLimit":2,"concurrencyPolicy":"Forbid","evented.callTimeout":"30s","evented.deadLetter.enabled":true,"evented.kvHistory":1,"failedJobsHistoryLimit":3,"restartPolicy":"OnFailure","secretConsuming.bind.engenhoNative.binding":"node-file","secretConsuming.bind.kubernetesOci.binding":"external-secret","successfulJobsHistoryLimit":1}
{{- end -}}
