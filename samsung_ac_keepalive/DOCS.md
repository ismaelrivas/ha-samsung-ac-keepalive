# Samsung AC Keepalive

Local HTTP (`80/tcp`) and legacy TLS (`443/tcp`) responder for Samsung air conditioners using the legacy DPLUG / AC14K protocol (port `2878`) that drop off Wi-Fi or spam DNS/HTTPS retries after the December 1, 2026 Samsung Smart Appliance cloud shutdown.

This app works alongside **any** local Home Assistant integration (`climate_ip` / `samsungrac`, `samsung_ac_dplug`, etc.) without patching the integration itself.

---

## Why this app is needed

Older Samsung Wi-Fi modules periodically contact `*.samsungsmartappliance.com` (`device-auth`, `s1`, `s3`, `www`). Depending on firmware generation, affected units exhibit two main behaviors after the cloud shutdown:

1. **HTTP connectivity check (`GET /OpenAPI/service/cerm/device/test`)**
   Some units poll port `80` (either directly or after a TLS `protocol_version` alert on port `443`) and expect:
   - `200 OK`
   - `Content-Type: binary/octet-stream`
   - Exact 13-byte body: `Test Success\n` (`5465737420537563636573730a`)
2. **Legacy TLS 1.0 device-auth seedkey check (`GET /openapi/service/cerm/device/auth/seedkey`)**
   Other units connect strictly over **TLS 1.0** on port `443` without falling back to port `80`, requesting `/openapi/service/cerm/device/auth/seedkey`. Blocking DNS (`NXDOMAIN`) triggers a ~5-second DNS query storm, and rejecting TLS 1.0 or returning `404` triggers ~10-second HTTPS + 60-second DNS retries. Returning Samsung's official `HTTP 400` XML payload (`<err code="2003" msg="Device is unauthorized."/>`) over TLS 1.0 stops the retry loop cleanly while keeping local port `2878` stable.

> **Note about `ac14k_m.pem`:** Samsung units do **not** validate the server CA certificate on outbound port `443` checks. `ac14k_m.pem` is only used for local DPLUG mTLS on TCP port `2878`. At first startup, this app generates a unique self-signed certificate inside `/data/ssl` automatically.

---

## Configuration

### Options

| Option | Default | Description |
| --- | --- | --- |
| `allowed_networks` | `["127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"]` | IP/CIDR allowlist enforced by Nginx (`allow ...; deny all;`). Restrict this to your AC's IP (plus Docker bridge subnets if needed), or set `[]` to allow all IPs. |
| `enable_tls_v1` | `true` | Enables `TLSv1` and `TLSv1.1` with OpenSSL `ALL:@SECLEVEL=0` on port `443`. Required by legacy Samsung Wi-Fi modules. |
| `seedkey_mode` | `unauthorized_xml` | Response for `GET /openapi/service/cerm/device/auth/seedkey`: `unauthorized_xml` (`400` + Samsung XML error `2003`) or `not_found` (`404`). |
| `log_level` | `warn` | Nginx error log verbosity (`info`, `notice`, `warn`, `error`). Use `info` temporarily when debugging TLS handshakes. |
| `log_requests` | `true` | Logs every incoming HTTP/HTTPS request to stdout (client IP, TLS protocol/cipher, `Host`, path, status, bytes). |

### Network ports

- **`80/tcp`**: HTTP endpoint (`GET /OpenAPI/service/cerm/device/test`). Must be reachable by the AC on port `80` if your firmware uses plain HTTP fallback.
- **`443/tcp`**: HTTPS endpoint (`TLSv1.0+`). Must be reachable by the AC on port `443` if your firmware requires TLS 1.0.

If you only need one of the two ports (or run another service on host port `80`/`443`), clear the conflicting port mapping in the **Network** section of the app configuration tab in Home Assistant.

---

## DNS rewrite setup

Point the `*.samsungsmartappliance.com` hostnames queried by your AC to the **LAN IP of your Home Assistant host** (or standalone Docker host). Scoping rules strictly to the AC's IP is recommended so other LAN devices remain unaffected.

### AdGuard Home (Custom filtering rules)

Add these rules under **Filters -> Custom filtering rules** (do **not** use *DNS rewrites*, because *DNS rewrites* does not support `$client=` per-client scoping). Replace `<AC_IP>` with your AC's IP address and `<HA_HOST_IP>` with your Home Assistant / Docker host IP:

```text
||device-auth.samsungsmartappliance.com^$client='<AC_IP>',dnsrewrite=NOERROR;A;<HA_HOST_IP>
||s1.samsungsmartappliance.com^$client='<AC_IP>',dnsrewrite=NOERROR;A;<HA_HOST_IP>
||s3.samsungsmartappliance.com^$client='<AC_IP>',dnsrewrite=NOERROR;A;<HA_HOST_IP>
||www.samsungsmartappliance.com^$client='<AC_IP>',dnsrewrite=NOERROR;A;<HA_HOST_IP>
```

Optional NTP rewrite for units that query `time.nuri.net` (keeps the AC's internal clock and the `device_clock` sensor in `climate_ip` synchronized):

```text
||time.nuri.net^$client='<AC_IP>',dnsrewrite=NOERROR;CNAME;pool.ntp.org
```

- Make sure your AC uses AdGuard Home as its DNS server (via your router's DHCP settings).
- If the AC is configured as a *Persistent client* with custom settings (`Use global settings` disabled), verify that **Filtering** is enabled for that client so custom filtering rules are applied.

### Pi-hole (`Local DNS` -> `DNS Records`)

Add A records pointing to `<HA_HOST_IP>` for the hostname(s) your AC queries (check the Pi-hole Query Log filtered by `<AC_IP>`):

- `device-auth.samsungsmartappliance.com` -> `<HA_HOST_IP>`
- `s1.samsungsmartappliance.com` -> `<HA_HOST_IP>`
- `s3.samsungsmartappliance.com` -> `<HA_HOST_IP>`
- `www.samsungsmartappliance.com` -> `<HA_HOST_IP>`

### dnsmasq / OpenWrt

```conf
address=/device-auth.samsungsmartappliance.com/<HA_HOST_IP>
address=/s1.samsungsmartappliance.com/<HA_HOST_IP>
address=/s3.samsungsmartappliance.com/<HA_HOST_IP>
address=/www.samsungsmartappliance.com/<HA_HOST_IP>
```

---

## Handling port 80 / 443 conflicts & Internet exposure

- **Home Assistant HTTPS on port 8123 (`WAN:443 -> LAN:8123` router port-forward):**
  Home Assistant Core listens on port `8123`, not `443`. As long as your router only forwards external `WAN:443` to `8123`, host port `443` is still free on the LAN for this app and is not exposed to the Internet.
- **AdGuard Home add-on with `ssl: true`:**
  AdGuard Home binds `127.0.0.1:443` on the host loopback when SSL is enabled, which prevents another container from binding `0.0.0.0:443`. Either disable HTTPS/DoH in AdGuard Home if unused, change AdGuard's HTTPS port, or run this app on a secondary LAN host / unmap `443/tcp` if your unit uses port `80` fallback.
- **Reverse proxies (Nginx Proxy Manager, Caddy, Traefik):**
  A standard HTTPS reverse proxy configured for TLS 1.2/1.3 cannot terminate TLS 1.0 connections from legacy Samsung ACs. If port `443` is already owned by a proxy, use an L4 TCP/SNI passthrough stream for `*.samsungsmartappliance.com` (never HTTP-to-HTTPS redirect port `80`!), or unmap `443/tcp` if your AC falls back to plain HTTP on port `80`.
- **Host exposed directly on port `80`/`443` to the Internet:**
  Because TLS 1.0 and `SECLEVEL=0` are insecure on the public Internet, keep `allowed_networks` restricted to your LAN (or your AC's exact `/32` IP) and verify that `allow`/`deny all;` rejects external addresses.

---

## Verification

From any Linux/macOS host or SSH add-on on the same LAN (replace `<HA_HOST_IP>` with your host IP):

```sh
# 1. Verify exact 13-byte HTTP keepalive response
curl -i -s http://<HA_HOST_IP>/OpenAPI/service/cerm/device/test | cat -A

# 2. Verify legacy TLS 1.0 handshake + seedkey XML response (OpenSSL 3.x requires SECLEVEL=0)
printf 'GET /openapi/service/cerm/device/auth/seedkey HTTP/1.1\r\nHost: device-auth.samsungsmartappliance.com\r\nConnection: close\r\n\r\n' | \
  openssl s_client -quiet -connect <HA_HOST_IP>:443 -servername device-auth.samsungsmartappliance.com -tls1 -cipher 'ALL:@SECLEVEL=0'

# 3. Verify legacy TLS 1.0 + /OpenAPI/service/cerm/device/test
printf 'GET /OpenAPI/service/cerm/device/test HTTP/1.1\r\nHost: s1.samsungsmartappliance.com\r\nConnection: close\r\n\r\n' | \
  openssl s_client -quiet -connect <HA_HOST_IP>:443 -servername s1.samsungsmartappliance.com -tls1 -cipher 'ALL:@SECLEVEL=0'
```

Power-cycle or reconnect the air conditioner after adding DNS rules and watch the app logs to confirm incoming requests and responses.

---

## Acknowledgments

This app exists thanks to the community investigation following the December 1, 2026 Samsung Smart Appliance cloud shutdown:

- **[@porech](https://github.com/porech)** — author of [`porech/samsung_ac_dplug`](https://github.com/porech/samsung_ac_dplug) and [`porech/pysamsung-dplug`](https://github.com/porech/pysamsung-dplug), and maintainer of [`docs/legacy-connectivity.md`](https://github.com/porech/samsung_ac_dplug/blob/main/docs/legacy-connectivity.md).
- **[@ale-rinaldi](https://github.com/ale-rinaldi)**, **[@adfhogan](https://github.com/adfhogan)**, and **[@surgeon84fr](https://github.com/surgeon84fr)** — for their packet captures, root-cause analysis, and verification of the `/OpenAPI/service/cerm/device/test` payload and DNS behavior in [`porech/samsung_ac_dplug#33`](https://github.com/porech/samsung_ac_dplug/issues/33).

This app, its container packaging, and its documentation were developed with the assistance of [Google Gemini](https://gemini.google.com/).
