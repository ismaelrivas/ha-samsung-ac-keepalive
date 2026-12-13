FROM docker.io/library/nginx:alpine

RUN apk add --no-cache jq openssl \
    && mkdir -p /www \
    && printf 'Test Success\n' > /www/test \
    && printf '<?xml version="1.0" encoding="UTF-8"?>\n<rsp stat="fail">\n  <err code="2003" msg="Device is unauthorized."/>\n  <desc></desc>\n</rsp>\n' > /www/seedkey_err.xml \
    && [ "$(wc -c < /www/test)" -eq 13 ] \
    && [ "$(wc -c < /www/seedkey_err.xml)" -eq 131 ] \
    && chmod 644 /www/test /www/seedkey_err.xml

COPY rootfs /

RUN sed -i 's/\r$//' /usr/local/bin/run.sh \
    && chmod 755 /usr/local/bin/run.sh

LABEL \
    org.opencontainers.image.title="Samsung AC Keepalive" \
    org.opencontainers.image.description="Local HTTP/HTTPS keepalive responder for legacy Samsung air conditioners" \
    org.opencontainers.image.source="https://github.com/ismaelrivas/ha-samsung-ac-keepalive" \
    org.opencontainers.image.licenses="MIT"

ENTRYPOINT ["/usr/local/bin/run.sh"]
