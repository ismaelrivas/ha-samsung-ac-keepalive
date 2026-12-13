# Samsung AC Keepalive — Home Assistant App Repository

[![Open your Home Assistant instance and show the add add-on repository dialog with a specific repository URL pre-filled.](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Fismaelrivas%2Fha-samsung-ac-keepalive)

A lightweight, multi-architecture (`amd64` / `aarch64`) Home Assistant App (Add-on) and standalone Docker container that answers local HTTP/HTTPS connectivity checks for legacy Samsung air conditioners affected by the **December 1, 2026 Samsung Smart Appliance cloud shutdown**.

It keeps local DPLUG (`TCP/2878`) units from dropping Wi-Fi or flooding local DNS/HTTPS resolvers with retries, and works alongside any Home Assistant integration, including:

- [`ismaelrivas/samsungrac`](https://github.com/ismaelrivas/samsungrac) (`climate_ip`)
- [`porech/samsung_ac_dplug`](https://github.com/porech/samsung_ac_dplug)

---

## Features

- **Exact HTTP & HTTPS keepalive response (`GET /OpenAPI/service/cerm/device/test`)**
  Returns `200 OK` (`Content-Type: binary/octet-stream`, exact 13-byte body `Test Success\n`).
- **Legacy TLS 1.0 / 1.1 support (`443/tcp`)**
  Enables `TLSv1` / `TLSv1.1` (`ALL:@SECLEVEL=0`) out of the box for older Samsung Wi-Fi modules that fail against modern TLS 1.2+ servers.
- **Device-auth seedkey responder (`GET /openapi/service/cerm/device/auth/seedkey`)**
  Returns Samsung's official `400 Bad Request` XML (`<err code="2003" msg="Device is unauthorized."/>`, configurable to `404`), cleanly silencing ~10 s HTTPS and ~60 s DNS retry loops observed on legacy firmware.
- **Per-instance runtime TLS certificate**
  Generates a unique self-signed RSA 2048 certificate inside `/data/ssl` on first start rather than shipping a shared private key in the container image.
- **LAN CIDR access control**
  Restricts access to private LAN ranges (`allowed_networks`) by default via Nginx `allow`/`deny all;` rules.

---

## Installation (Home Assistant OS / Supervised)

### One-click repository setup

Click the **Add repository** badge above, or add this URL manually in Home Assistant:

1. Go to **Settings -> Apps -> App store** (or **Settings -> Add-ons -> Add-on Store**).
2. Open the top-right menu (`...`) -> **Repositories**.
3. Add `https://github.com/ismaelrivas/ha-samsung-ac-keepalive` and click **Add**.
4. Find **Samsung AC Keepalive**, install it, configure DNS rewrites for your AC (see [`samsung_ac_keepalive/DOCS.md`](./samsung_ac_keepalive/DOCS.md)), and start the app.

---

## Standalone Docker / Docker Compose (Home Assistant Container)

Pre-built multi-architecture images are published to GHCR at `ghcr.io/ismaelrivas/samsung-ac-keepalive:latest`:

```yaml
services:
  samsung-ac-keepalive:
    image: ghcr.io/ismaelrivas/samsung-ac-keepalive:latest
    container_name: samsung-ac-keepalive
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    environment:
      ALLOWED_NETWORKS: "127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"
      ENABLE_TLS_V1: "true"
      SEEDKEY_MODE: "unauthorized_xml"
      LOG_LEVEL: "warn"
      LOG_REQUESTS: "true"
    volumes:
      - ./data:/data
```

---

## Acknowledgments

This project builds directly on the community research and captures shared after the December 1, 2026 Samsung Smart Appliance shutdown:

- **[@porech](https://github.com/porech)** — for [`porech/samsung_ac_dplug`](https://github.com/porech/samsung_ac_dplug), [`porech/pysamsung-dplug`](https://github.com/porech/pysamsung-dplug), and [`docs/legacy-connectivity.md`](https://github.com/porech/samsung_ac_dplug/blob/main/docs/legacy-connectivity.md).
- **[@ale-rinaldi](https://github.com/ale-rinaldi)**, **[@adfhogan](https://github.com/adfhogan)**, and **[@surgeon84fr](https://github.com/surgeon84fr)** — for their packet captures, root-cause findings, and local HTTP responder verification in [`porech/samsung_ac_dplug#33`](https://github.com/porech/samsung_ac_dplug/issues/33).

This app, its container packaging, and its documentation were developed with the assistance of [Google Gemini](https://gemini.google.com/).

---

## License

[MIT](./LICENSE)
