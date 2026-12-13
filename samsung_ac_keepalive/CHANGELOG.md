# Changelog

## 1.0.0

- Initial public release.
- Serves `GET /OpenAPI/service/cerm/device/test` (`200 OK`, `binary/octet-stream`, exact 13-byte body `Test Success\n`) on HTTP port 80 and HTTPS port 443.
- Serves `GET /openapi/service/cerm/device/auth/seedkey` with configurable `unauthorized_xml` (`HTTP 400`, official Samsung `<err code="2003" msg="Device is unauthorized."/>` XML payload) or `not_found` (`HTTP 404`).
- Enables legacy TLS 1.0 / 1.1 (`ALL:@SECLEVEL=0`, `MinProtocol TLSv1`) on port 443 via `enable_tls_v1`.
- Generates a unique self-signed RSA 2048 certificate at first startup under `/data/ssl` with SAN coverage for `*.samsungsmartappliance.com`.
- Adds `allowed_networks` CIDR ACL filtering, configurable `log_level`, `log_requests`, English/Spanish translations, and multi-arch (`amd64`, `aarch64`) container support.
