{{/*
Name of all resources of this release.
If the release name already contains the chart name (release "tasklist-frontend",
chart "frontend"), the release name is used as it is: tasklist-frontend.
*/}}
{{- define "frontend.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else if contains .Chart.Name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{/* Labels used to select the pods. They must never change after the first install. */}}
{{- define "frontend.selectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/* Standard Kubernetes labels put on every resource. */}}
{{- define "frontend.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "frontend.selectorLabels" . }}
app.kubernetes.io/version: {{ .Values.appVersion | replace "+" "_" | trunc 63 | quote }}
app.kubernetes.io/component: frontend
app.kubernetes.io/part-of: tasklist
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}
