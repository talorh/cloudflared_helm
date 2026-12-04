{{/* Names and labels */}}

{{- define "cloudflared.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "cloudflared.fullname" -}}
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

{{- define "cloudflared.selectorLabels" -}}
app.kubernetes.io/name: {{ include "cloudflared.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "cloudflared.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "cloudflared.selectorLabels" . }}
app.kubernetes.io/version: {{ include "cloudflared.imageTag" . | trunc 63 | trimSuffix "-" | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: cloudflared
{{- with .Values.commonLabels }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{/* Call with (dict "root" $ "tunnel" $tunnel). */}}
{{- define "cloudflared.tunnelSelectorLabels" -}}
{{ include "cloudflared.selectorLabels" .root }}
cloudflared/tunnel: {{ .tunnel.name }}
{{- end }}

{{- define "cloudflared.tunnelLabels" -}}
{{ include "cloudflared.labels" .root }}
cloudflared/tunnel: {{ .tunnel.name }}
app.kubernetes.io/component: connector
{{- end }}

{{- define "cloudflared.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "cloudflared.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "cloudflared.imageTag" -}}
{{- .Values.image.tag | default .Chart.AppVersion }}
{{- end }}

{{- define "cloudflared.image" -}}
{{- $repo := .Values.image.repository }}
{{- if .Values.image.registry }}
{{- $repo = printf "%s/%s" .Values.image.registry .Values.image.repository }}
{{- end }}
{{- if .Values.image.digest }}
{{- printf "%s@%s" $repo .Values.image.digest }}
{{- else }}
{{- printf "%s:%s" $repo (include "cloudflared.imageTag" .) }}
{{- end }}
{{- end }}

{{/* Platform */}}

{{- define "cloudflared.isOpenShift" -}}
{{- if eq .Values.platform "openshift" }}true
{{- else if and (eq .Values.platform "auto") (.Capabilities.APIVersions.Has "security.openshift.io/v1") }}true
{{- end }}
{{- end }}

{{/*
restricted SCCs assign the UID, GID and fsGroup from the namespace range and reject a
pod that asks for the image's 65532, so those fields are left out under them.
*/}}
{{- define "cloudflared.sccAssignsIds" -}}
{{- if and (include "cloudflared.isOpenShift" .) (regexMatch "^restricted(-v[0-9]+)?$" .Values.openshift.scc) }}true{{ end }}
{{- end }}

{{- define "cloudflared.podSecurityContext" -}}
{{- $ctx := deepCopy .Values.podSecurityContext }}
{{- if include "cloudflared.sccAssignsIds" . }}
{{- $ctx = omit $ctx "runAsUser" "runAsGroup" "fsGroup" }}
{{- end }}
{{- if .Values.icmpProxy }}
{{- $sysctls := list }}
{{- range ($ctx.sysctls | default list) }}
{{- if ne .name "net.ipv4.ping_group_range" }}
{{- $sysctls = append $sysctls . }}
{{- end }}
{{- end }}
{{- /*
Only the process's own group, as the Ansible role does. OpenShift runs arbitrary UIDs in
group 0. A wider range fails where the pod has a user namespace, as unmapped GIDs are rejected.
*/}}
{{- $gid := int ($ctx.runAsGroup | default 0) }}
{{- $sysctls = append $sysctls (dict "name" "net.ipv4.ping_group_range" "value" (printf "%d %d" $gid $gid)) }}
{{- $_ := set $ctx "sysctls" $sysctls }}
{{- end }}
{{- toYaml $ctx }}
{{- end }}

{{- define "cloudflared.containerSecurityContext" -}}
{{- $ctx := deepCopy .Values.securityContext }}
{{- if include "cloudflared.sccAssignsIds" . }}
{{- $ctx = omit $ctx "runAsUser" "runAsGroup" }}
{{- end }}
{{- toYaml $ctx }}
{{- end }}

{{/* Secrets */}}

{{/* tunnelTokens and tunnelCredentials accept a map or a JSON string. */}}
{{- define "cloudflared.secretMap" -}}
{{- $value := . | default dict }}
{{- if kindIs "string" $value }}
{{- $value = (trim $value | default "{}") | fromJson }}
{{- if hasKey $value "Error" }}
{{- fail "tunnelTokens and tunnelCredentials must be a map or a JSON object string." }}
{{- end }}
{{- end }}
{{- toJson $value }}
{{- end }}

{{- define "cloudflared.tokens" -}}
{{- include "cloudflared.secretMap" .Values.tunnelTokens }}
{{- end }}

{{- define "cloudflared.credentials" -}}
{{- $out := dict }}
{{- range $name, $value := (include "cloudflared.secretMap" .Values.tunnelCredentials | fromJson) }}
{{- if kindIs "string" $value }}
{{- $value = (trim $value | default "{}") | fromJson }}
{{- end }}
{{- $_ := set $out $name $value }}
{{- end }}
{{- toJson $out }}
{{- end }}

{{/*
Resolve every tunnel: defaults, mode, secret source and object names. Fails on invalid
input. The result holds no secrets, only where to find them.
*/}}
{{- define "cloudflared.tunnels" -}}
{{- $root := . }}
{{- $fullname := include "cloudflared.fullname" . }}
{{- $tokens := include "cloudflared.tokens" . | fromJson }}
{{- $credentials := include "cloudflared.credentials" . | fromJson }}
{{- $uuid := "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$" }}
{{- $names := list }}
{{- $out := list }}
{{- range $index, $tunnel := .Values.tunnels }}
{{- $name := $tunnel.name | default "" }}
{{- if not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $name) }}
{{- fail (printf "tunnels[%d]: name %q must be lower-case letters, digits and hyphens, starting and ending with a letter or digit." $index $name) }}
{{- end }}
{{- if has $name $names }}
{{- fail (printf "tunnels: name %q is used twice." $name) }}
{{- end }}
{{- $names = append $names $name }}
{{- $resourceName := printf "%s-%s" $fullname $name }}
{{- if gt (len $resourceName) 63 }}
{{- fail (printf "tunnel %s: object name %q is over 63 characters. Shorten the tunnel name, the release name or set fullnameOverride." $name $resourceName) }}
{{- end }}

{{- $t := deepCopy $root.Values.tunnelDefaults }}
{{- range $key, $value := $tunnel }}
{{- $_ := set $t $key $value }}
{{- end }}
{{- if not (hasKey $tunnel "enabled") }}
{{- $_ := set $t "enabled" true }}
{{- end }}
{{- $_ := set $t "resourceName" $resourceName }}
{{- $local := gt (len ($t.ingress | default list)) 0 }}
{{- $_ := set $t "mode" (ternary "local" "remote" $local) }}
{{- $secretFile := ternary "credentials.json" "token" $local }}
{{- $_ := set $t "secretFile" $secretFile }}

{{- $sources := list }}
{{- if get $tokens $name }}{{ $sources = append $sources "tunnelTokens" }}{{ end }}
{{- if get $credentials $name }}{{ $sources = append $sources "tunnelCredentials" }}{{ end }}
{{- if ($t.existingSecret | default dict).name }}{{ $sources = append $sources "existingSecret" }}{{ end }}
{{- if ($t.secretProviderClass | default dict).name }}{{ $sources = append $sources "secretProviderClass" }}{{ end }}
{{- if ne (len $sources) 1 }}
{{- fail (printf "tunnel %s: needs exactly one secret source (tunnelTokens, tunnelCredentials, existingSecret or secretProviderClass), found %d: %s." $name (len $sources) (join ", " $sources)) }}
{{- end }}
{{- $source := first $sources }}
{{- $_ := set $t "secretSource" $source }}
{{- /* A CSI provider writes each object under its objectAlias, which may differ. */}}
{{- if and (eq $source "secretProviderClass") $t.secretProviderClass.file }}
{{- $_ := set $t "secretFile" $t.secretProviderClass.file }}
{{- end }}
{{- if and $local (eq $source "tunnelTokens") }}
{{- fail (printf "tunnel %s: has ingress rules, so it is locally managed and needs credentials JSON, not a token. Remove its ingress to run it remotely managed." $name) }}
{{- end }}
{{- if and (not $local) (eq $source "tunnelCredentials") }}
{{- fail (printf "tunnel %s: has credentials JSON but no ingress rules. A locally managed tunnel needs ingress ending in a catch-all such as \"- service: http_status:404\"." $name) }}
{{- end }}

{{- if eq $source "tunnelTokens" }}
{{- $token := regexReplaceAll "\\s" (get $tokens $name | toString) "" }}
{{- $decoded := dict }}
{{- if regexMatch "^[A-Za-z0-9+/_=-]+$" $token }}
{{- $decoded = $token | b64dec | fromJson }}
{{- end }}
{{- if not (and (hasKey $decoded "a") (hasKey $decoded "t") (hasKey $decoded "s")) }}
{{- fail (printf "tunnel %s: the token is not well formed. Paste the whole token: base64 JSON with a, t and s keys." $name) }}
{{- end }}
{{- end }}

{{- if eq $source "tunnelCredentials" }}
{{- $c := get $credentials $name }}
{{- if not (and (kindIs "map" $c) (hasKey $c "AccountTag") (hasKey $c "TunnelSecret") (hasKey $c "TunnelID")) }}
{{- fail (printf "tunnel %s: credentials JSON needs AccountTag, TunnelSecret and TunnelID." $name) }}
{{- end }}
{{- if not $t.tunnelId }}
{{- $_ := set $t "tunnelId" $c.TunnelID }}
{{- end }}
{{- end }}

{{- if $local }}
{{- if not (regexMatch $uuid (toString ($t.tunnelId | default ""))) }}
{{- fail (printf "tunnel %s: locally managed tunnels need tunnelId, the tunnel UUID (taken from the credentials JSON when the chart holds it)." $name) }}
{{- end }}
{{- $last := last $t.ingress }}
{{- if or (not (kindIs "map" $last)) (hasKey $last "hostname") (hasKey $last "path") }}
{{- fail (printf "tunnel %s: the last ingress rule must match everything, for example \"- service: http_status:404\"." $name) }}
{{- end }}
{{- else if $t.tunnelId }}
{{- fail (printf "tunnel %s: tunnelId only applies to locally managed tunnels (with ingress). A token already names its tunnel." $name) }}
{{- end }}

{{- if and $t.postQuantum (eq (toString $t.protocol) "http2") }}
{{- fail (printf "tunnel %s: protocol http2 cannot carry post-quantum key agreement. Use quic or auto, or set postQuantum false." $name) }}
{{- end }}

{{- $out = append $out $t }}
{{- end }}
{{- toJson $out }}
{{- end }}

{{/* Call with (dict "root" $ "tunnel" $tunnel). */}}
{{- define "cloudflared.config" -}}
{{- $t := .tunnel }}
{{- $config := dict
  "no-autoupdate" true
  "metrics" (printf "0.0.0.0:%d" (int .root.Values.metrics.port))
  "protocol" $t.protocol
  "loglevel" $t.loglevel
  "edge-ip-version" (toString $t.edgeIpVersion)
  "grace-period" $t.gracePeriod
}}
{{- if $t.postQuantum }}
{{- $_ := set $config "post-quantum" true }}
{{- end }}
{{- if $t.region }}
{{- $_ := set $config "region" $t.region }}
{{- end }}
{{- with $t.tags }}
{{- $tags := list }}
{{- range $key := keys . | sortAlpha }}
{{- $tags = append $tags (printf "%s=%v" $key (get $t.tags $key)) }}
{{- end }}
{{- $_ := set $config "tag" $tags }}
{{- end }}
{{- if eq $t.mode "local" }}
{{- $_ := set $config "tunnel" $t.tunnelId }}
{{- $_ := set $config "credentials-file" (printf "/etc/cloudflared/secret/%s" $t.secretFile) }}
{{- with $t.originRequest }}
{{- $_ := set $config "originRequest" . }}
{{- end }}
{{- $_ := set $config "ingress" $t.ingress }}
{{- else }}
{{- $_ := set $config "token-file" (printf "/etc/cloudflared/secret/%s" $t.secretFile) }}
{{- end }}
{{- range $key, $value := ($t.extraConfig | default dict) }}
{{- $_ := set $config $key $value }}
{{- end }}
{{- toYaml $config }}
{{- end }}

{{/* The secret's data for a tunnel whose secret the chart holds. Call with (dict "root" $ "tunnel" $tunnel). */}}
{{- define "cloudflared.secretData" -}}
{{- $t := .tunnel }}
{{- if eq $t.secretSource "tunnelTokens" }}
{{- $token := regexReplaceAll "\\s" (get (include "cloudflared.tokens" .root | fromJson) $t.name | toString) "" }}
{{- $t.secretFile }}: {{ $token | b64enc | quote }}
{{- else if eq $t.secretSource "tunnelCredentials" }}
{{- $t.secretFile }}: {{ get (include "cloudflared.credentials" .root | fromJson) $t.name | toJson | b64enc | quote }}
{{- end }}
{{- end }}
