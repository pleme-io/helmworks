{{- define "pleme-lib.defaults.v1" -}}
{"alerting.gapFor":"10m","alerting.gapWindow":"1h","alerting.severity":"normal","alerting.silentTicks":3,"alerting.tickSeconds":30,"backoffLimit":2,"concurrencyPolicy":"Forbid","failedJobsHistoryLimit":3,"restartPolicy":"OnFailure","successfulJobsHistoryLimit":1}
{{- end -}}
