{{- define "node.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "node.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "node.labels" -}}
helm.sh/chart: {{ include "node.chart" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
chainflip.io/chain: {{ .Values.network.chain.name }}
chainflip.io/role: {{ .Values.common.role }}
{{- end }}

{{/*-----------*/}}

{{- define "chainflip-node.fullname" -}}
{{- $name := "chainflip-node" }}
{{- if .Values.node.fullnameOverride }}
{{- .Values.node.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- if or (eq .Values.common.role "lp") (eq .Values.common.role "broker") }}
{{- printf "%s-%s-%s" .Release.Name $name .Values.common.role | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "chainflip-node.labels" -}}
{{ include "node.labels" . }}
{{ include "chainflip-node.selectorLabels" . }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "chainflip-node.selectorLabels" -}}
chainflip.io/unit: chainflip-node
chainflip.io/name: {{ include "node.fullname" . }}
{{- end }}

{{/*
Chain name
*/}}
{{- define "chainflip-node.chain" -}}
{{- $chain := .Values.network.chain.name | required ".Values.network.chain.name is required." -}}
{{- if .Values.network.chain.chainspecUrl }}
{{- printf "%s/%s.chainspec.json" .Values.common.basePath $chain }}
{{- else -}}
{{- printf "%s" $chain }}
{{- end }}
{{- end }}

{{/*
chainflip-node image
*/}}
{{- define "chainflip-node.image" -}}
{{ printf "%s:%s" .Values.node.image.repository (.Values.node.image.tag | default .Values.network.chain.name) }}
{{- end }}

{{/*
Database path */}}
{{- define "chainflip-node.databasePath" -}}
{{- $titlechain := .Values.network.chain.name | title | required ".Values.network.chain.name is required." -}}
{{- printf "%s/chains/Chainflip-%s" .Values.common.basePath $titlechain }}
{{- end }}

{{/*---------*/}}

{{- define "chainflip-engine.fullname" -}}
{{- $name := "chainflip-engine" }}
{{- if .Values.engine.fullnameOverride }}
{{- .Values.engine.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "chainflip-engine.labels" -}}
{{ include "node.labels" . }}
{{ include "chainflip-engine.selectorLabels" . }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "chainflip-engine.selectorLabels" -}}
chainflip.io/name: {{ include "node.fullname" . }}
chainflip.io/unit: chainflip-engine
{{- end }}

{{/*-----------*/}}
{{- define "chainflip-cli.fullname" -}}
{{- $name := "chainflip-cli" }}
{{- if .Values.cli.fullnameOverride }}
{{- .Values.node.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
chainflip-engine image
*/}}
{{- define "chainflip-engine.image" -}}
{{ printf "%s:%s" .Values.engine.image.repository (.Values.engine.image.tag | default .Values.network.chain.name) }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "chainflip-cli.labels" -}}
{{ include "node.labels" . }}
{{ include "chainflip-cli.selectorLabels" . }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "chainflip-cli.selectorLabels" -}}
chainflip.io/unit: chainflip-cli
{{- end }}

{{/*
chainflip-cli image
*/}}
{{- define "chainflip-cli.image" -}}
{{ printf "%s:%s" .Values.cli.image.repository (.Values.cli.image.tag | default .Values.node.image.tag | default .Values.network.chain.name) }}
{{- end }}

{{/* Volume source shared by the engine and CLI. */}}
{{- define "chainflip-engine.settingsVolume" -}}
{{- if .Values.engine.settings.existingSecret }}
{{- if .Values.engine.settings.existingConfigMap }}
{{- fail "Set only one of engine.settings.existingSecret and engine.settings.existingConfigMap." }}
{{- end }}
secret:
  secretName: {{ .Values.engine.settings.existingSecret | quote }}
  items:
    - key: Settings.toml
      path: Settings.toml
{{- else }}
configMap:
  name: {{ .Values.engine.settings.existingConfigMap | default (include "chainflip-engine.fullname" .) }}
{{- end }}
{{- end }}

{{- define "node.workloadPodSecurity" -}}
{{- $mount := .Values.common.automountServiceAccountToken -}}
{{- if ne (kindOf $mount) "invalid" -}}
{{- if not (kindIs "bool" $mount) }}{{ fail "common.automountServiceAccountToken must be a boolean or null." }}{{ end -}}
automountServiceAccountToken: {{ $mount }}
{{ end -}}
securityContext:
  {{- toYaml (mergeOverwrite (dict "runAsUser" 1000 "runAsGroup" 1000 "fsGroup" 1000) (.Values.common.podSecurityContext | default dict)) | nindent 2 }}
{{- end }}

{{- define "node.containerSecurity" -}}
{{- with .Values.common.containerSecurityContext }}
securityContext:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}

{{- define "node.tmpMount" -}}
{{- if (.Values.common.containerSecurityContext | default dict).readOnlyRootFilesystem }}
- name: tmp
  mountPath: /tmp
{{- end }}
{{- end }}
