<div align="right">

[中文版](README.md)

</div>

<div align="center">

```text
   _   _
  | \ | |_   ___  __
  |  \| | | | \ \/ /   Nyx Modular Proxy Suite
  | |\  | |_| |>  <    Modular · Minimal · Verifiable
  |_| \_|\__, /_/\_\
         |___/
```

# Nyx

**A modular proxy deployment and operations suite for ordinary Linux VPS instances: no domain required, a single sing-box core, per-host randomized defaults, and subscriptions that keep older clients working.**

[![Version](https://img.shields.io/badge/Version-v1.2.0-7c3aed?style=flat-square)](https://github.com/zwaxdapkun/Nyx/releases)
[![Core](https://img.shields.io/badge/Core-Sing--box%201.12%2B%20%7C%20Argo-0ea5e9?style=flat-square)](https://github.com/SagerNet/sing-box)
[![Platform](https://img.shields.io/badge/OS-Debian%20%7C%20Ubuntu%20%7C%20CentOS%20%7C%20Alpine-10b981?style=flat-square)](#requirements)
[![Arch](https://img.shields.io/badge/Arch-amd64%20%7C%20arm64%20%7C%20armv7%20%7C%20386-f59e0b?style=flat-square)](#requirements)

[Quick Start](#quick-start) · [Plans](#preset-plans) · [Compatibility](#protocol-and-client-compatibility) · [Commands](#commands) · [Optional Features](#optional-features) · [FAQ](#faq) · [Security and Changelog](#security-and-changelog)

</div>

---

## Contents

- [Why Nyx](#why-nyx)
- [Architecture](#architecture)
- [Requirements](#requirements)
- [Quick Start](#quick-start)
- [Preset Plans](#preset-plans)
- [Protocol and Client Compatibility](#protocol-and-client-compatibility)
- [Commands](#commands)
- [Optional Features](#optional-features)
- [Upgrade](#upgrade)
- [Uninstall](#uninstall)
- [Trust and Safety](#trust-and-safety)
- [FAQ](#faq)
- [Disclaimer](#disclaimer)
- [Security and Changelog](#security-and-changelog)

---

## Why Nyx

Proxy installers tend to fail in one of two ways: they install a long list of protocols whether you need them or not, widening the exposed port surface and leaving residue behind on uninstall; or they assume you own a domain and are comfortable wiring up a reverse proxy before anything works.

Nyx is built for regular VPS instances, small NAT hosts, and high-latency links where a plain, predictable setup matters more than protocol count. Five engineering rules shape the design:

- **No domain required, domain optional.** Plan A runs VLESS-Reality-Vision direct over TCP plus three WebSocket protocols through a single Cloudflare Argo tunnel, with no domain and no certificate to manage. If you do own a domain, the same install can switch to ACME certificates and a fixed Argo tunnel without changing the overall layout.
- **Per-host randomized defaults.** Each server gets its own discrete random ports, random credentials, random tunnel paths, and a per-host randomized AnyTLS padding scheme (`padding_scheme`). High-frequency public SNI targets are excluded from the built-in list, and when TCP port 443 is free, Nyx offers to assign it to the main direct protocol.
- **Built-in SNI selection.** No external scripts: Nyx speed-tests 30 independent well-known sites concurrently, can optionally scan unused neighbors in the local `/24` range, and checks custom domains against four criteria (TLS 1.3, ALPN `h2`, `X25519`, certificate validity). The Reality camouflage domain can be swapped in place without changing ports or keys.
- **Two subscription flavors, plus terminal QR codes.** Nyx writes both `clash.yaml` (full modern profile) and `clash-legacy.yaml` (AnyTLS, Mieru, Sudoku, and ECH stripped out, so older Android Clash Meta builds import it instead of rejecting the whole file). `nyx qr` renders a per-node QR code in the terminal using pure Python, so you can import a node by scanning instead of exposing a plain-HTTP subscription URL.
- **Install only what you select, remove only what was installed.** Unselected protocols download no binaries, open no ports, and start no processes. Everything runs under `systemd` with restart-on-failure, and uninstall rolls back firewall and port-hopping rules against an install ledger, verifying each rule and printing a three-part report: removed, kept (with reasons), and failed.

Optional extras, off by default: [NaiveProxy heterogeneous backup](#naiveproxy-heterogeneous-backup), [Reality own-domain camouflage](#reality-own-domain-camouflage), [WARP routing](#warp-routing-unlock), [egress rescue (`nyx save-ip`)](#egress-rescue-nyx-save-ip), [IP-certificate HTTPS subscriptions](#ip-certificate-https-subscriptions), and [backup/restore](#backup-and-restore).

---

## Architecture

```mermaid
flowchart LR
    Client["Clients<br/>(Clash Verge Rev / Karing / Shadowrocket / FlClash)"]

    subgraph Direct["Direct TCP channels"]
        RV["VLESS-Reality-Vision<br/>(port 443 if free, else random)"]
        AT["AnyTLS (optional)<br/>(per-host random padding)"]
    end

    subgraph Argo["One Argo tunnel, three paths"]
        CF["Cloudflare edge / preferred domains"]
        AR["nyx-argo-router<br/>(local path router)"]
        VM["VMess-WS (widest client support)"]
        VL["VLESS-WS"]
        TR["Trojan-WS"]
    end

    SB["sing-box 1.12+ core<br/>(local DNS · domain_resolver · BBR+FQ)"]

    Client --> RV & AT --> SB
    Client --> CF --> AR
    AR --> VM & VL & TR --> SB
```

---

## Requirements

| Item | Supported |
| :--- | :--- |
| Operating system | Debian, Ubuntu, CentOS, Alpine |
| Architecture | amd64, arm64, armv7, 386 |
| Access | root on the VPS |
| Domain | Not required; optional for ACME certificates and a fixed Argo tunnel |

Notes:

- Mieru and Sudoku upstreams publish amd64/arm64 builds only. Selecting them on another architecture fails with a clear error; Nyx never installs an unverified file as a fallback.
- On NAT hosts, direct protocols need the forwarded port to match the deployed port. The Argo paths do not depend on inbound ports and work as a fallback. Hysteria2 port hopping usually does not work behind NAT; leave it off there.
- If your cloud provider has a security group, open the deployed ports there as well. `nyx status` lists what Nyx opened locally.

---

## Quick Start

### Interactive install (recommended)

Log in to the VPS as `root` and run:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/zwaxdapkun/Nyx/main/nyx.sh)
```

Press Enter to accept the default, **Plan A** (VLESS-Reality-Vision + Argo three-path: VMess / VLESS / Trojan). It is plain TCP, avoids UDP variability on high-latency links, and suits most mainstream clients. Older Android Clash Meta builds should import `clash-legacy.yaml`.

When the install finishes, import a node in one of two ways:

1. **Terminal QR code (preferred):** run `nyx qr` in your SSH session and scan the code with your client. Nothing is exposed over plain HTTP.
2. **Subscription URL:** run `nyx info` to see the subscription addresses, import one, then immediately run `nyx sub-off` to close the subscription port.

> [!WARNING]
> A subscription URL carries your node credentials. The path contains a 32-character random token and the service closes automatically after 15 minutes by default, withdrawing its firewall rule. Even so, import promptly and run `nyx sub-off` right after, or use `nyx qr` instead.

### Non-interactive install

For scripted setups, environment variables replace the prompts. This example deploys Plan A, auto-selects the fastest SNI from the built-in list, and prefers port 443 when it is free:

```bash
AUTO_MODE=1 PROTOCOLS="A" SNI="auto" PREFER_443=1 bash <(curl -fsSL https://raw.githubusercontent.com/zwaxdapkun/Nyx/main/nyx.sh)
```

See [Environment variables](#environment-variables) for the full list.

---

## Preset Plans

| Plan | Composition | Protocols included | When to pick it |
| :---: | :--- | :--- | :--- |
| **A** *(default)* | Direct TCP + Argo fallback | `VLESS-Reality-Vision` + Argo three-path (VMess/VLESS/Trojan) | Most hosts and links; no UDP involved; broad client support |
| **B** | Two direct TCP lines + Argo | `VLESS-Reality-Vision` + `AnyTLS` + Argo three-path | Adds a second direct line with randomized padding; legacy subscription included |
| **C** | Direct only + optional UDP | `VLESS-Reality-Vision` + `AnyTLS` + `Hysteria2` | Links where UDP performs well and you do not want the Argo paths |
| **D** | Custom selection | Any subset of the 10 supported protocols | You know exactly which protocols you want; nothing else is installed |

Re-running the installer (`nyx install`) lets you switch plans later. Ports and credentials are kept by default, so existing direct-node client configs keep working; only the temporary Argo tunnel domain changes, which means re-importing the subscription once.

---

## Protocol and Client Compatibility

The table below describes protocol and field support. It does not mean every client version has been tested on every network. Actual connections also depend on the client core version, DNS policy, UDP handling, and the network path.

| Protocol | Transport | Clash Verge Rev / FlClash | Android Clash Meta (CMFA) | Shadowrocket (iOS) | v2rayN / v2rayNG | Notes |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **VLESS-Reality-Vision** | TCP | ✅ | ⚠️ supported; direct timeouts seen in limited testing | ✅ | ✅ | Main direct line; no certificate needed |
| **Argo: VMess-WS** | TCP (CDN) | ✅ | ✅ | ✅ | ✅ | Fallback path; AEAD (`alterId: 0`) |
| **Argo: VLESS-WS / Trojan-WS** | TCP (CDN) | ✅ | ✅ | ✅ | ✅ | Share the same tunnel as VMess; no extra process |
| **AnyTLS** | TCP | ✅ | ⚠️ needs `v2.11+`; direct timeouts seen in limited testing | ⚠️ needs `v2.2.80+` | ⚠️ needs sing-box core | Per-host random padding; older CMFA: use the legacy subscription |
| **Hysteria2 / TUIC v5** | QUIC/UDP | ✅ | ⚠️ supported; results vary by version and network | ✅ | ✅ | Optional UDP acceleration; some mobile networks throttle UDP |
| **NaiveProxy** (optional) | TCP (HTTP/2 over TLS) | ⚠️ needs Mihomo core `v1.19.36+`; Verge bundled core does not support it | ⚠️ same; FlClash official builds do not mention support | ✅ needs `v2.2.79+` | ⚠️ needs sing-box core | Own domain required; not in the main subscription, see below |
| **Snell v4 / Mieru / Sudoku** | TCP | ✅ (Mihomo) | ⚠️ partial | ⚠️ Snell only | ❌ | Separate on-demand processes for specific needs |

### Client suggestions from limited testing

These are suggestions based on limited tests on 2026-12-24 and 2026-12-25, not a compatibility guarantee:

- **iOS:** try Shadowrocket or Karing first.
- **Android:** try Karing first; FlClash is an alternative. In the tests so far, FlClash results varied by VPS and node type, so retest with another client if direct nodes time out.
- **PC:** try Clash Verge Rev first; Karing and FlClash are alternatives.
- **CMFA:** direct-node timeouts appeared in the limited 2026-12-24 tests, so it is not listed first for now. That does not mean every version or network is affected. For older-build import problems, use `clash-legacy.yaml` as described below.

Karing uses a sing-box-based core, and the Nyx server also uses sing-box. That may reduce cross-implementation differences, but it is only a possible explanation, not proof that every version and network will work. Get Karing only from official channels: [karing.app](https://karing.app), [GitHub KaringX/karing](https://github.com/KaringX/karing), or search the App Store for `karing vpn`. On Android, download from the official site or GitHub to avoid look-alike sources.

> [!IMPORTANT]
> With Plan B, or whenever AnyTLS / Mieru / Sudoku are selected, Nyx writes two subscriptions side by side: `clash.yaml` for modern clients and `clash-legacy.yaml` with newer protocols and ECH fields removed. Android Clash Meta `v2.8`–`v2.10` should import `clash-legacy.yaml`; the modern file would fail to load entirely on those versions.

Argo nodes also include a few Cloudflare preferred-domain entry points next to the tunnel domain. They exist so a polluted or degraded tunnel-domain DNS answer does not take the node down; traffic still goes through your tunnel. If you prefer not to use third-party domains, delete those nodes in your client and keep the tunnel-domain node.

---

## Commands

After installation, the `nyx` command is registered at `/usr/local/bin/nyx`. Running it with no arguments opens an interactive panel with a live status summary. The panel interface is currently in Chinese; all subcommands below work as shown regardless.

```text
nyx                # Open the interactive panel (with live status summary)
nyx qr             # Show a per-node QR code in the terminal (pure Python, no HTTP exposure)
nyx info           # Show all node links and both subscription URLs (modern + legacy)
nyx status         # Show systemd service states, opened ports, and port-hopping rules
nyx doctor         # Read-only checks for config, services, listeners, DNS, and resources (masked output)
nyx doctor --sni   # Same, plus an external TLS recheck of the current Reality SNI target
nyx sni            # Run SNI selection and hot-swap the Reality camouflage domain
nyx sub-on [min]   # Temporarily enable the subscription service (auto-off after 15 min by default)
nyx sub-off        # Disable the subscription service now and withdraw its firewall rule
nyx restart        # Restart all enabled Nyx services
nyx update         # Update core components to Nyx's pinned, verified versions (rollback on failure)
nyx self-update    # Update Nyx itself from GitHub Releases (SHA256SUMS verified, no downgrades)
nyx save-ip        # Switch to WARP global egress when egress IP location is wrong (--off restores)
nyx outbound       # Switch outbound IP preference (IPv4 first / IPv6 first / IPv4 only, with rollback)
nyx version        # Show Nyx script, config, and core component versions
nyx install        # Re-run protocol selection (keeps existing ports and credentials by default)
nyx backup [path]  # Archive /etc/nyx config and info.txt (contains credentials, mode 600)
nyx restore <file> # Restore config from a backup archive (integrity checked, no auto-restart)
nyx restore --check <file> # Read-only archive check: integrity, paths, version and time
nyx uninstall      # Uninstall with ledger-based rollback and a three-part cleanup report
```

<a id="environment-variables"></a>

<details>
<summary>Environment variables</summary>

| Variable | Values / example | Default | Meaning |
| :--- | :--- | :--- | :--- |
| `AUTO_MODE` | `1` / `0` | `0` | `1` runs a fully non-interactive deployment |
| `PROTOCOLS` | `A` / `B` / `C` or `"1 3 5"` | `A` | Preset plan, or custom protocol numbers |
| `SNI` | `auto` or a domain | `www.microsoft.com` | `auto` speed-tests the built-in list and picks the fastest |
| `PREFER_443` | `1` / `0` | `0` | Assign free TCP 443 to the main direct protocol |
| `ENABLE_ECH` | `0` / `1` | `0` | Enable ECH for Argo nodes in the modern `clash.yaml` |
| `CERT_MODE` | `self` / `acme` | `self` | Self-signed certificate, or Let's Encrypt via ACME |
| `ACME_DOMAIN` | `node.example.com` | empty | Domain for `CERT_MODE=acme` |
| `ARGO_TOKEN` | Cloudflare Tunnel token | empty | Set for a fixed tunnel; empty means a temporary tunnel |
| `ARGO_DOMAIN` | `argo.example.com` | empty | Domain bound to the fixed Argo tunnel |
| `HY2_HOP_RANGE` | `auto` / `32000-32080` / `none` | `none` | Hysteria2 UDP port hopping; `auto` generates a per-host range of width 80 |
| `HY2_OBFS` | `1` / `0` | `1` on fresh installs, kept as-is on upgrades | Hysteria2 salamander obfuscation (enabling it requires re-importing the node) |
| `ENABLE_TFO` | `0` / `1` | `0` | TCP Fast Open |
| `OUTBOUND_STRATEGY` | `prefer_ipv4` / `prefer_ipv6` / `ipv4_only` | `prefer_ipv4` | sing-box outbound IP preference |
| `SUB_TIMEOUT` | `900` / `0` | `900` | Seconds before the subscription service auto-closes (`0` = always on) |
| `WARP_UNLOCK` | `1` / `0` | `0` | WARP routing switch (listed domains via WARP, rest direct; falls back to direct on failure) |
| `WARP_UNLOCK_DOMAINS` | `netflix.com,openai.com` | built-in list | Comma-separated domain suffixes replacing the base unlock list |
| `WARP_EXTRA_DOMAINS` | `example.com,foo.bar` | empty (keeps saved) | Extra domain suffixes routed via WARP on top of the base list; `none` clears; persisted |
| `WARP_DIRECT_DOMAINS` | `example.com` | empty (keeps saved) | Direct-egress exceptions, highest priority; `none` clears; persisted |
| `SUB_HTTPS` | `1` / `0` | `0` | IP-certificate HTTPS subscription (needs port 80 reachable; falls back to HTTP with a warning) |
| `SUB_PORT` | `8443` etc. | empty (random, keeps saved) | Pin the subscription port; combines with `SUB_HTTPS`. Conflicts with occupied ports (e.g. Reality on 443) abort with a clear error before anything changes; no silent port switching. On NAT hosts `NAT_SUB_PORT` means the same; setting both requires equal values |
| `REALITY_DOMAIN` | `node.example.com` / `none` | empty (off) | Reality own-domain camouflage: the domain must resolve to this host (DNS only, no CDN proxy); certificate and local static site are automated, any failure falls back to a borrowed SNI; `none` disables |
| `KEEP_CREDS` | `1` / `0` | `1` | Keep existing ports, credentials, and padding scheme when re-running deployment |

</details>

<details>
<summary>Directories and systemd services</summary>

- **Runtime directory:** `/opt/nyx/` (core binaries, configs, certificates, `sni_scanner.py`, `qr_term.py`, `info.txt`)
- **Persistent config:** `/etc/nyx/` (`version`, `ports.env`, `creds.env`, `opened_ports.list`, `hy2_hop.conf`, `audit.log`)
- **Subscription directory:** `/var/www/nyx/<32-character random token>/` (`sub.txt` / `clash.yaml` / `clash-legacy.yaml` / `nodes.txt` / `surge.conf`)
- **Kernel tuning:** `/etc/sysctl.d/99-nyx-net.conf`
- **systemd services:** `nyx-singbox`, `nyx-argo-router`, `nyx-cloudflared`, `nyx-snell`, `nyx-sudoku`, `nyx-sub`, `nyx-hy2-hop`

</details>

---

## Optional Features

### NaiveProxy heterogeneous backup

Off by default. The intent in one sentence: give users who already own
a domain one more backup path that is heterogeneous to Reality, reusing
the existing domain and certificate setup, while adding no burden for
users without a domain. It does not replace the Reality default path
and is not part of Plans A/B/C; it is protocol 11 in the wizard, or
`NAIVE=1` layered on any plan (`NAIVE=0` forces it off).

Cost of enabling, stated up front:

- An own domain resolving to this host (DNS only, no CDN proxy) and a
  real certificate are required; clients cannot skip certificate
  validation, so a self-signed node would never connect. The domain
  defaults to `REALITY_DOMAIN` and shares its certificate, or set
  `NAIVE_DOMAIN=node.example.com` separately. Missing domain, DNS
  mismatch, or certificate failure skips Naive only, with the reason
  printed; other protocols deploy as usual. If Naive is the only
  selected protocol, deployment stops early with a clear error instead
  of producing an empty install.
- It listens on a random high TCP port alongside Reality on 443
  (`NAIVE_PORT` can pin it; 80/443 are refused). UDP goes through
  UoT; game-grade UDP behavior is not promised.

Client support, plainly: Shadowrocket `v2.2.79+` and Mihomo core
`v1.19.36+` support it. The Clash Verge Rev bundled core does not
(importing a subscription that contains Naive fails the whole file),
FlClash official builds do not mention Naive support, and Surge does
not support it.

Three subscription paths:

1. The main `clash.yaml` does **not** contain Naive and is
   byte-identical whether Naive is on or off, so existing clients
   (including Clash Verge Rev) are unaffected; `clash-legacy.yaml`
   does not contain it either.
2. A separate `clash-naive.yaml` holds all nodes including Naive, for
   Mihomo `v1.19.36+` and other naive-capable cores only; older cores
   reject the whole file.
3. The link subscription (`nodes.txt` / `sub.txt`) carries Naive
   share links: `http2://` is the Shadowrocket-native form (padding
   and UoT included; the UI shows type HTTP2, name `Nyx-Naive`), and
   `naive+https://` is the generic form. Updating the link
   subscription in Shadowrocket brings Naive along with it.

### Reality own-domain camouflage

Off by default. If you own a domain, point a subdomain's A record at this host (DNS only, no CDN proxy) and either accept the one-time prompt during install or preset `REALITY_DOMAIN=node.example.com`. Nyx then issues a certificate, serves a minimal local static site, and points the Reality handshake target at that site, so SNI, certificate, and IP agree with each other. Any failure along the way (DNS not propagated, certificate issuance, site health) falls back to a borrowed SNI with the reason printed; deployment is not blocked. `REALITY_DOMAIN=none` turns it off. Known limits: the local site negotiates ALPN `http/1.1` (no h2), and browsing the domain directly needs Reality on port 443; on other ports the camouflage still works but direct browsing does not, which is expected.

### Egress rescue (`nyx save-ip`)

When the egress IP location is wrong (judged to be in mainland China, breaking unlocks and access), `nyx save-ip` switches all egress to Cloudflare WARP and verifies the new egress; `nyx save-ip --off` restores the previous policy (direct, or the earlier WARP domain routing). It changes egress only and does not fix a blocked inbound IP. The WARP egress can itself be judged as mainland China or rejected by some services, and latency on free WARP routing can rise several-fold: this is an emergency measure, not a guarantee. If verification fails, the previous configuration is restored automatically.

### WARP routing unlock

Off by default (`WARP_UNLOCK=1` to enable, or select it in the wizard). When on, domains on the unlock list — streaming and AI services such as Netflix, Disney+, and OpenAI by default — egress through Cloudflare WARP, while all other traffic leaves directly from the VPS. The list is replaceable via `WARP_UNLOCK_DOMAINS` (comma-separated domain suffixes). `WARP_EXTRA_DOMAINS` appends suffixes on top of the base list and `WARP_DIRECT_DOMAINS` sets direct-egress exceptions with the highest priority; both persist across redeploys, `none` clears them, and they still apply when the base list is replaced. Invalid entries are reported and skipped. `nyx status` and `nyx doctor` show base/extra/exception counts only. The entry panel shows local VPS status with masked IPs and reads no external service. Node trouble: run `nyx doctor` first (read-only; includes system time-sync), then retest with a suggested client.

This is for hosts whose VPS egress IP is rejected by those services. If WARP registration fails, Nyx degrades to all-direct routing and the deployment continues; node availability does not depend on WARP. If you do not need it, leave it off.

### IP-certificate HTTPS subscriptions

Off by default (`SUB_HTTPS=1` to enable). Without owning a domain, Nyx can still serve the subscription over HTTPS using a Let's Encrypt short-lived IP certificate (160-hour validity, renewed automatically).

Requirements and failure behavior:

- Port 80 must be reachable for validation. On NAT hosts this usually fails, and the feature is skipped automatically.
- If issuance or renewal fails, Nyx falls back to plain HTTP and prints a clear warning. The nodes themselves are unaffected.
- HTTPS or not, the subscription is still time-limited: import, then run `nyx sub-off`.

This differs from `CERT_MODE=acme`, which issues a regular domain certificate for node endpoints when you do own a domain.

### Backup and restore

```bash
nyx backup            # Archive /etc/nyx and info.txt (default location: /root)
nyx restore <file>    # Restore config from an archive (integrity checked, services not auto-restarted)
```

The archive contains credentials and is written with mode `600`; store it accordingly. To migrate to a new VPS: install Nyx on the new host, run `nyx restore <archive>`, then re-run the same plan with `nyx install` so ports and credentials are preserved and client configs keep working.

Firewall changes are recorded in `/etc/nyx/audit.log`, and Nyx services restart automatically on failure (`Restart=on-failure`).

---

## Upgrade

Two different commands, two different scopes:

- `nyx update` updates the core components (sing-box, cloudflared, and friends) to the versions Nyx pins and verifies. Downloads are hash-checked before anything is replaced, and a failed health check rolls back automatically.
- `nyx self-update` updates the Nyx script itself from GitHub Releases, verifying `SHA256SUMS` and refusing downgrades. Available from v1.0.3 onward.

Component versions are pinned rather than tracking `latest`, so every download can be verified against a known sha256. Component bumps ship with Nyx releases; see the [changelog](#security-and-changelog).

Upgrading from an older release manually: back up first (`nyx backup`), download the new script and verify it against `SHA256SUMS`, replace it, then run `nyx install` with the same plan to keep ports and credentials. Re-running deployment preserves credentials by default (`KEEP_CREDS=1`); the temporary Argo tunnel domain will change, so re-import the subscription once. Step-by-step notes are in [UPGRADE.md](UPGRADE.md) (currently in Chinese).

---

## Uninstall

```bash
nyx uninstall
```

Uninstall works from the install ledger and install markers, not from guesswork:

- **Removed:** Nyx services, firewall rules (each verified as withdrawn, including port-hopping rules), the acme.sh copy Nyx installed, sysctl settings (restored from the pre-install snapshot), and Nyx directories.
- **Kept, and named in the report:** system dependency packages, cloud security-group rules, journal logs, and configs already imported into your clients.

The command ends with a three-part report — removed, kept with reasons, and anything that failed — so you can see exactly what state the host was left in.

---

## Trust and Safety

Nyx runs as root. Read the script before running it, as with any root installer. Since v1.0.3:

- **Pinned versions with sha256 verification.** sing-box, cloudflared, Snell, Mieru, Sudoku, and acme.sh are pinned to specific versions; downloads are hash-checked before being placed on disk, and a failed check leaves existing files untouched. Nothing tracks `latest`, and there is no `curl | sh` anywhere.
- **Updates roll back.** `nyx update` downloads and verifies before replacing, and rolls back if the service does not come up healthy. `nyx self-update` only accepts GitHub Releases with matching `SHA256SUMS` and refuses downgrades.
- **Failures are reported, not hidden.** Deployment ends with a per-service health check; partial failures are summarized with the commands to investigate, instead of an unconditional success message.
- **Subscriptions really close.** When a timed subscription expires, its firewall allowance is withdrawn too. Importing via `nyx qr` avoids the exposure entirely.
- **Credential files are mode `600`,** and the backup archive inherits that protection.

If credentials leak, re-run `nyx install` and choose not to keep existing credentials: everything rotates, old node links stop working, and clients re-import the new subscription. Do not paste full `nyx info` output in public places.

---

## FAQ

<details>
<summary><b>Getting started</b></summary>

### Do I need a domain?

No. Plan A (Reality + Argo three-path) works with no domain. Owning one lets you add ACME certificates and a fixed Argo tunnel later, on the same install.

### Which plan should I choose?

- **A (default):** Reality + Argo three-path, plain TCP, broad client support. Start here.
- **B:** A plus AnyTLS, a second direct TCP line with randomized padding.
- **C:** Reality + AnyTLS + Hysteria2, no Argo. For links where UDP works well.
- **D:** Custom subset of the 10 protocols, for users who know what they want.

### My link has high latency. Anything to watch for?

Prefer the TCP plans (A or B) and keep Hysteria2 as an optional extra rather than the only line, since UDP handling varies a lot across networks. The Argo paths add a Cloudflare hop, which can help or hurt depending on routing; the direct Reality line is the baseline to compare against.

### Does it work on a NAT host?

Yes. Direct protocols need the forwarded port to equal the deployed port; Argo paths need no inbound port and serve as the fallback. Hysteria2 port hopping generally does not work behind NAT — leave hopping off.

### What is Reality own-domain camouflage? Can I skip it?

It is optional and off by default; skipping it keeps the borrowed-SNI
mode and the default path unchanged. With your own domain resolving to
this host (DNS only, no CDN proxy), accept the install prompt or preset
`REALITY_DOMAIN=node.example.com`: certificate, local static site, and
Reality target are set up automatically, and any failure falls back to a
borrowed SNI with the reason printed. The local site negotiates ALPN
`http/1.1` (no h2), and browsing the domain directly needs Reality on
port 443.

### My egress IP is judged to be in mainland China. What can I do?

Run `nyx save-ip` to switch egress to Cloudflare WARP and verify the new
egress location; `nyx save-ip --off` restores the previous policy. It
changes egress only and does not fix a blocked inbound IP. Latency on
free WARP routing can rise several-fold, so treat it as an emergency
measure. Failed verification rolls back automatically.

### Can I pin the subscription port, together with HTTPS?

Yes: `SUB_PORT=8443` pins the port and combines with `SUB_HTTPS=1`.
Conflicts with occupied ports such as Reality on 443 abort with a clear
error before anything changes; Nyx never silently switches ports.

### What about the `/24` neighbor scan in SNI selection?

It probes neighboring IPs in the same `/24` block, which can trigger abuse complaints to your cloud provider. It is off by default and asks for explicit confirmation in the wizard. If unsure, skip it and use the built-in site speed test or a custom domain.

</details>

<details>
<summary><b>Clients and subscriptions</b></summary>

### Android direct nodes time out, but Argo nodes connect. What should I check?

Run `nyx doctor` on the VPS first to check the server config, services, listeners, and DNS. Then retest with a suggested client — Karing first on Android, with FlClash as an alternative. If another client works, the original client's version, core, or DNS/routing settings are the more likely place to look. If several clients time out, check the cloud security group, opened ports, and network path. One timeout alone does not identify the cause.

### TUIC shows "failed" while Reality / AnyTLS show "timeout". Is that the same problem?

Treat them separately. TUIC uses QUIC/UDP, so check the UDP port and security group, client TUIC support, and how the network handles UDP. Reality and AnyTLS are direct TCP; timeouts there more often involve the TCP path, client core, or DNS/routing settings. Run `nyx doctor` for the server side, then retest each protocol with a suggested client.

### Older Android Clash Meta rejects the subscription. Why?

Import `clash-legacy.yaml` instead. The modern `clash.yaml` contains fields (AnyTLS, Mieru, Sudoku, ECH) that older cores do not recognize, and those builds fail the whole file rather than skipping unknown entries. The legacy file has them stripped out.

### Nodes are missing, or the subscription will not load. Why?

Separate "subscription not fetched" from "nodes filtered out": Nyx
serves fixed subscription files by path and does not vary content by
client user-agent. An older core that does not recognize newer
protocol fields can fail the whole file, which looks like a failed
fetch or missing nodes. Older Android Clash Meta should use
`clash-legacy.yaml`. With Naive enabled, Clash Verge Rev should stay
on the main `clash.yaml` (no Naive inside) and not import
`clash-naive.yaml`. If Shadowrocket does not show Naive, check that
you subscribed via the link subscription (`nodes.txt` / `sub.txt`),
not a Clash YAML subscription.

### What is NaiveProxy here? Should I enable it?

An optional heterogeneous backup, off by default: one more backup
path for users who already own a domain, reusing the existing domain
and certificate setup, with no burden for users without a domain.
The cost: own domain plus a real certificate, a random high port,
UDP via UoT. Only Shadowrocket `v2.2.79+` and Mihomo core
`v1.19.36+` support it; the Clash Verge Rev bundled core, FlClash
official builds, and Surge do not. Without a domain or a supporting
client, leave it off; the default path is unaffected. See
[NaiveProxy heterogeneous backup](#naiveproxy-heterogeneous-backup).

### Is a plain-HTTP subscription URL safe?

The path carries a 32-character random token, the service auto-closes after 15 minutes by default, and its firewall rule is withdrawn on close. Safer still: `nyx qr` for terminal QR import, `nyx sub-off` immediately after importing, or enable [IP-certificate HTTPS](#ip-certificate-https-subscriptions).

### Why did my Argo nodes stop working after a while?

Temporary tunnel domains change whenever cloudflared restarts, which invalidates Argo nodes in older subscriptions. Re-import a fresh subscription, or bind your own domain and use a fixed tunnel (`ARGO_TOKEN` / `ARGO_DOMAIN`) for a stable address.

### What are the preferred-domain nodes next to the tunnel domain?

Extra Cloudflare entry points for the same tunnel, there to survive DNS pollution or degradation of the tunnel domain itself. Traffic still runs through your tunnel. Delete them in your client if you would rather only use the tunnel domain.

</details>

<details>
<summary><b>Hysteria2</b></summary>

### Hysteria2 does not connect. What should I check first?

Run `nyx doctor` on the VPS and check the Hy2 service, UDP listener, hopping range, and obfuscation settings for consistency. Then confirm the cloud security group allows the Hy2 port — and the whole hopping range if hopping is enabled — and that the client re-imported the node after obfuscation was turned on. `nyx doctor` is read-only; it does not change config or restart services.

### Should salamander obfuscation be on?

Fresh installs default to on; upgrades from v1.0.2 and earlier keep it off so existing clients keep working without re-import. Turning it on requires re-importing the Hysteria2 node, and very old clients may not support it — the wizard can switch it off.

### What does port hopping do, and why is it off by default?

Hopping rotates the client across a range of UDP ports, which helps against per-port QoS or blocking. It is off by default because if your cloud security group does not allow the whole range, the client simply cannot connect. `HY2_HOP_RANGE=auto` generates a per-host range of width 80; remember to open that range in the security group.

</details>

<details>
<summary><b>Operations</b></summary>

### A service shows `active` but the proxy does not connect.

Run `nyx doctor` for a read-only check, then `nyx status` for services and ports. If doctor reports no clear failure, retest with a suggested client. If it still fails, check the cloud security group, opened ports, and `journalctl -u nyx-singbox -n 30 --no-pager` before re-running `nyx install` with the same plan to refresh configs and the tunnel.

### Will reinstalling lose my ports and credentials?

No — `KEEP_CREDS=1` is the default, so direct-node client configs keep working. The temporary Argo domain changes, so re-import the subscription once. Choose not to keep credentials in the wizard when you want a full rotation.

### Why aren't components the latest versions?

Pinning is what makes sha256 verification and known-good compatibility possible. Component updates arrive with Nyx releases and are listed in the changelog.

</details>

---

## Disclaimer

This project is provided for network operations research, Linux system tuning, and studying proxy protocols. Comply with the laws and regulations of your country or region, and do not use it for unlawful purposes or to harm network security.

---

## Security and Changelog

- [SECURITY.md](SECURITY.md) — how to report a vulnerability, and what Nyx does and does not protect against. *(Currently in Chinese.)*
- [CHANGELOG.md](CHANGELOG.md) — release-by-release list of changes, from v1.0.0 to the current version. *(Currently in Chinese.)*
- [UPGRADE.md](UPGRADE.md) — step-by-step upgrade notes between releases. *(Currently in Chinese.)*
