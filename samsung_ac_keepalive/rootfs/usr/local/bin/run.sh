#!/bin/sh
set -eu

DRY_RUN="${DRY_RUN:-0}"
if [ "${1:-}" = "--render-only" ]; then
    DRY_RUN=1
fi

OPTIONS_FILE="${OPTIONS_FILE:-/data/options.json}"
NGINX_CONF_OUT="${NGINX_CONF_OUT:-/tmp/nginx.conf}"

log_info() {
    printf '[INFO] %s\n' "$1" >&2
}

log_warn() {
    printf '[WARN] %s\n' "$1" >&2
}

# Read configuration from HAOS /data/options.json or fall back to env vars
if [ -f "${OPTIONS_FILE}" ]; then
    ENABLE_TLS_V1="$(jq -r 'if has("enable_tls_v1") and .enable_tls_v1 != null then (.enable_tls_v1 | tostring) else "true" end' "${OPTIONS_FILE}")"
    SEEDKEY_MODE="$(jq -r 'if has("seedkey_mode") and .seedkey_mode != null then .seedkey_mode else "unauthorized_xml" end' "${OPTIONS_FILE}")"
    LOG_LEVEL="$(jq -r 'if has("log_level") and .log_level != null then .log_level else "warn" end' "${OPTIONS_FILE}")"
    LOG_REQUESTS="$(jq -r 'if has("log_requests") and .log_requests != null then (.log_requests | tostring) else "true" end' "${OPTIONS_FILE}")"
    RAW_NETWORKS="$(jq -r 'if has("allowed_networks") and (.allowed_networks | type == "array") then (.allowed_networks[] | tostring) else "127.0.0.0/8","10.0.0.0/8","172.16.0.0/12","192.168.0.0/16" end' "${OPTIONS_FILE}")"
else
    ENABLE_TLS_V1="${ENABLE_TLS_V1:-true}"
    SEEDKEY_MODE="${SEEDKEY_MODE:-unauthorized_xml}"
    LOG_LEVEL="${LOG_LEVEL:-warn}"
    LOG_REQUESTS="${LOG_REQUESTS:-true}"
    if [ "${ALLOWED_NETWORKS+set}" = "set" ]; then
        RAW_NETWORKS="$(printf '%s\n' "${ALLOWED_NETWORKS}" | tr ',' '\n' | tr ' ' '\n')"
    else
        RAW_NETWORKS="127.0.0.0/8
10.0.0.0/8
172.16.0.0/12
192.168.0.0/16"
    fi
fi

# Validate scalar options
case "${LOG_LEVEL}" in
    info|notice|warn|error) ;;
    *)
        log_warn "Invalid log_level '${LOG_LEVEL}', falling back to 'warn'"
        LOG_LEVEL="warn"
        ;;
esac

case "${SEEDKEY_MODE}" in
    unauthorized_xml|not_found) ;;
    *)
        log_warn "Invalid seedkey_mode '${SEEDKEY_MODE}', falling back to 'unauthorized_xml'"
        SEEDKEY_MODE="unauthorized_xml"
        ;;
esac

case "${ENABLE_TLS_V1}" in
    true|false) ;;
    *)
        log_warn "Invalid enable_tls_v1 '${ENABLE_TLS_V1}', falling back to 'true'"
        ENABLE_TLS_V1="true"
        ;;
esac

case "${LOG_REQUESTS}" in
    true|false) ;;
    *)
        log_warn "Invalid log_requests '${LOG_REQUESTS}', falling back to 'true'"
        LOG_REQUESTS="true"
        ;;
esac

# Build nginx allow/deny rules safely
ACCESS_RULES=""
HAS_ACCESS_RULE=0
OLD_IFS="${IFS}"
IFS='
'
for entry in ${RAW_NETWORKS}; do
    cidr="$(printf '%s' "${entry}" | tr -d ' \t\r')"
    [ -z "${cidr}" ] && continue
    if printf '%s\n' "${cidr}" | grep -Eq '^[0-9a-fA-F.:/]+$'; then
        ACCESS_RULES="${ACCESS_RULES}        allow ${cidr};
"
        HAS_ACCESS_RULE=1
    else
        log_warn "Skipping invalid allowed_networks entry: '${cidr}'"
    fi
done
IFS="${OLD_IFS}"

if [ "${HAS_ACCESS_RULE}" -eq 1 ]; then
    ACCESS_RULES="${ACCESS_RULES}        deny all;"
else
    log_warn "allowed_networks is empty; allowing requests from all client IPs"
    ACCESS_RULES="        # Access unrestricted (allowed_networks is empty)"
fi

# Manage runtime self-signed certificate
if [ -z "${SSL_DIR:-}" ]; then
    if [ -d /data ] && [ -w /data ]; then
        SSL_DIR="/data/ssl"
    else
        SSL_DIR="/tmp/ssl"
    fi
fi
mkdir -p "${SSL_DIR}"

CERT_FILE="${SSL_DIR}/dummy.crt"
KEY_FILE="${SSL_DIR}/dummy.key"

if [ "${SKIP_CERT_GEN:-0}" != "1" ]; then
    if [ ! -f "${CERT_FILE}" ] || [ ! -f "${KEY_FILE}" ] || ! openssl x509 -checkend 2592000 -noout -in "${CERT_FILE}" >/dev/null 2>&1; then
        log_info "Generating runtime self-signed TLS certificate in ${SSL_DIR}"
        openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
            -keyout "${KEY_FILE}" \
            -out "${CERT_FILE}" \
            -subj "/CN=device-auth.samsungsmartappliance.com" \
            -addext "subjectAltName=DNS:*.samsungsmartappliance.com,DNS:device-auth.samsungsmartappliance.com,DNS:s1.samsungsmartappliance.com,DNS:s3.samsungsmartappliance.com,DNS:www.samsungsmartappliance.com" \
            >/dev/null 2>&1
        chmod 600 "${KEY_FILE}"
        chmod 644 "${CERT_FILE}"
    fi
fi

if [ "${LOG_REQUESTS}" = "true" ]; then
    ACCESS_LOG_DIRECTIVE="access_log /dev/stdout keepalive;"
else
    ACCESS_LOG_DIRECTIVE="access_log off;"
fi

if [ "${ENABLE_TLS_V1}" = "true" ]; then
    TLS_CONFIG="        ssl_protocols TLSv1 TLSv1.1 TLSv1.2 TLSv1.3;
        ssl_ciphers ALL:@SECLEVEL=0;
        ssl_prefer_server_ciphers off;
        ssl_conf_command MinProtocol TLSv1;"
else
    TLS_CONFIG="        ssl_protocols TLSv1.2 TLSv1.3;
        ssl_ciphers HIGH:!aNULL:!MD5;
        ssl_prefer_server_ciphers off;"
fi

if [ "${SEEDKEY_MODE}" = "unauthorized_xml" ]; then
    SEEDKEY_LOCATION="        location = /openapi/service/cerm/device/auth/seedkey {
            error_page 400 /_seedkey_err.xml;
            return 400;
        }"
else
    SEEDKEY_LOCATION="        location = /openapi/service/cerm/device/auth/seedkey {
            return 404;
        }"
fi

cat > "${NGINX_CONF_OUT}" <<EOF
user nginx;
worker_processes 1;
pid /tmp/nginx.pid;
error_log /dev/stderr ${LOG_LEVEL};

events {
    worker_connections 64;
}

http {
    server_tokens off;
    sendfile on;
    gzip off;
    keepalive_timeout 15;

    log_format keepalive '\$remote_addr [\$time_local] scheme=\$scheme ssl=\$ssl_protocol/\$ssl_cipher host=\$host "\$request" \$status \$body_bytes_sent';
    ${ACCESS_LOG_DIRECTIVE}

    server {
        listen 80 default_server;
        server_name _;

${ACCESS_RULES}

        location = /_seedkey_err.xml {
            internal;
            types {}
            default_type text/xml;
            alias /www/seedkey_err.xml;
        }

        location = /OpenAPI/service/cerm/device/test {
            types {}
            default_type binary/octet-stream;
            alias /www/test;
        }

${SEEDKEY_LOCATION}

        location / {
            return 404;
        }
    }

    server {
        listen 443 ssl default_server;
        server_name _;

        ssl_certificate ${CERT_FILE};
        ssl_certificate_key ${KEY_FILE};
${TLS_CONFIG}

${ACCESS_RULES}

        location = /_seedkey_err.xml {
            internal;
            types {}
            default_type text/xml;
            alias /www/seedkey_err.xml;
        }

        location = /OpenAPI/service/cerm/device/test {
            types {}
            default_type binary/octet-stream;
            alias /www/test;
        }

${SEEDKEY_LOCATION}

        location / {
            return 404;
        }
    }
}
EOF

if [ "${DRY_RUN}" = "1" ]; then
    log_info "Dry run complete; rendered nginx config to ${NGINX_CONF_OUT}"
    exit 0
fi

log_info "Starting Samsung AC Keepalive (tls_v1=${ENABLE_TLS_V1}, seedkey_mode=${SEEDKEY_MODE}, log_level=${LOG_LEVEL}, log_requests=${LOG_REQUESTS})"
/usr/sbin/nginx -t -c "${NGINX_CONF_OUT}"
exec /usr/sbin/nginx -c "${NGINX_CONF_OUT}" -g "daemon off;"
