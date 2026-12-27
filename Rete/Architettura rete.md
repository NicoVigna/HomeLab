[← HomeLab](../README.md)

# Architettura di rete

## Connettività

La connessione Internet è una linea **TIM FWA con CGNAT**: il provider non assegna un
IPv4 pubblico e non è possibile alcun port forwarding o accesso diretto dall'esterno.
Tutta l'architettura è quindi pensata per la sola rete locale; l'amministrazione
remota passa dall'agente Hermes sul Server Debian, che apre lui le connessioni verso
Telegram/WhatsApp.

La LAN è piatta, `192.168.1.0/24`, gateway `192.168.1.1` (CPE TIM).

```mermaid
flowchart TB
    inet["Internet - TIM FWA (CGNAT)"]
    upstream["DNS upstream cifrati (Cloudflare DoH, Google/Quad9 DoT)"]
    tg["Telegram / WhatsApp"]
    cpe["CPE TIM FWA (192.168.1.1)"]

    subgraph lan["LAN piatta 192.168.1.0/24"]
        clients["Client LAN (.50-.59 workstation, .60-.65 IoT, .100-.199 DHCP)"]

        subgraph debian["Server Debian - 192.168.1.40 (H24)"]
            adg["AdGuard Home - host (DNS 53, DHCP, UI 8080)"]
            npm["Nginx Proxy Manager (80, 443 TLS, admin 81)"]
            dash["homelab-dashboard (rete npm_default, porta 8000)"]
            hermes["Hermes Agent (192.168.1.40:9119)"]
            sync["Syncthing (8384, 22000, 21027)"]
            wt["Watchtower (04:00 UTC)"]
            wd["wan-watchdog.timer (ogni 60 s)"]
        end

        subgraph ubuntu["Server Ubuntu - 192.168.1.41 (on-demand WoL)"]
            immich["Immich Server (2283) + ML CUDA + Postgres + Valkey"]
        end
    end

    inet <--> cpe
    cpe <--> lan
    clients -- "DHCP + DNS *.lab.example" --> adg
    adg -- "DoH / DoT" --> upstream
    clients -- "HTTPS 443" --> npm
    npm -- "adguard.lab.example" --> adg
    npm -- "dash.lab.example (npm_default)" --> dash
    npm -- "hermes.lab.example" --> hermes
    npm -- "immich.lab.example (WS)" --> immich
    clients -. "LAN diretta 8384" .-> sync
    clients -. "LAN diretta 9119" .-> hermes
    clients -. "LAN diretta 2283" .-> immich
    hermes -- "Uscente" --> tg
    wd -. "Sonde CPE / WAN" .-> cpe
    wd -. "Notifiche Telegram" .-> tg
    dash -- "WoL / SSH" --> ubuntu
    hermes -- "WoL / SSH" --> ubuntu
```

## Indirizzamento

| Indirizzo / range | Uso |
| --- | --- |
| `192.168.1.1` | Gateway (CPE TIM FWA) |
| `192.168.1.40` | **Server Debian** — indirizzo statico |
| `192.168.1.41` | **Server Ubuntu** — indirizzo statico in netplan (non dipende dal DHCP) |
| `192.168.1.50–.59` | Postazioni e workstation (lease statici AdGuard) |
| `192.168.1.60–.65` | IoT: inverter fotovoltaico, boiler, climatizzatori (lease statici AdGuard) |
| `192.168.1.100–.199` | Pool DHCP dinamico (telefoni, ospiti) |

Il DHCP è gestito da AdGuard Home con lease da 24 h. I lease statici sono stati
assegnati via API per i dispositivi da identificare con un nome stabile.

## Servizi di rete sul Server Debian

### AdGuard Home — DNS e DHCP

- assegna gli indirizzi via DHCP e risolve tutti i nomi della rete;
- filtra le richieste in base alle liste abilitate;
- inoltra verso **upstream cifrati** (DoH Cloudflare, DoT Google e Quad9) con
  `upstream_mode: parallel`, più fallback DNS in chiaro e bootstrap;
- cache ottimistica attiva: le risposte note restano servibili anche se gli
  upstream sono temporaneamente irraggiungibili;
- rewrite locale wildcard: `*.lab.example` → `192.168.1.40`, così i dispositivi
  interni risolvono i vhost senza interrogare Internet.

### Nginx Proxy Manager — reverse proxy e TLS

Ascolta sulla LAN su `80`/`443` (interfaccia di amministrazione su `81`). Pubblica i
servizi interni per nome; il certificato è un wildcard Let's Encrypt `*.lab.example`
ottenuto con **DNS challenge Cloudflare** e un token API con soli permessi di zona.

| Vhost | Destinazione | Servizio |
| --- | --- | --- |
| `adguard.lab.example` | `192.168.1.40:8080` | AdGuard Home |
| `dash.lab.example` | `homelab-dashboard:8000` (rete Docker `npm_default`) | Homelab Dashboard |
| `hermes.lab.example` | `192.168.1.40:9119` | Hermes Agent — dashboard del gateway |
| `immich.lab.example` | `192.168.1.41:2283` | Immich (Server Ubuntu) |

Note:

- il vhost di Immich usa un `location /` personalizzato con `proxy_http_version 1.1`
  e gli header `Upgrade`/`Connection`, altrimenti il WebSocket non passa;
- `homelab-dashboard` non pubblica porte sull'host: ascolta internamente su `8000`
  nella rete Docker `npm_default` e si raggiunge solo tramite NPM (`dash.lab.example`);
- il gateway di `hermes-agent` pubblica invece `192.168.1.40:9119` sull'interfaccia
  LAN del Server Debian (necessario finché NPM inoltra all'IP dell'host): è quindi
  raggiungibile anche direttamente in LAN oltre che tramite `hermes.lab.example`,
  mentre l'API server interno resta su `127.0.0.1`.

## Servizi, porte, reti ed esposizione

| Servizio | Host | Rete Docker | Porte host | Vhost HTTPS | Esposizione effettiva |
| --- | --- | --- | --- | --- | --- |
| AdGuard Home | Server Debian | `host` | `53` (DNS), `8080` (UI), DHCP | `adguard.lab.example` | LAN diretta + NPM |
| Nginx Proxy Manager | Server Debian | `npm_default` | `80/tcp`, `443/tcp`, `81/tcp` (admin) | `*.lab.example` | LAN (`80/443/81`) |
| Homelab Dashboard | Server Debian | `npm_default` | nessuna (`expose: 8000`) | `dash.lab.example` | Solo via NPM |
| Hermes Agent | Server Debian | bridge dedicato | `192.168.1.40:9119/tcp` | `hermes.lab.example` | LAN diretta (`9119`) + NPM; bot solo uscente (Telegram/WhatsApp) |
| Syncthing | Server Debian | bridge dedicato | `8384/tcp` (UI), `22000/tcp+udp`, `21027/udp` | — | LAN diretta (`8384` UI + sync P2P) |
| Watchtower | Server Debian | bridge dedicato | nessuna | — | Solo interno (socket Docker) |
| WAN watchdog | Server Debian | systemd host | nessuna | — | Solo uscente (sonde + Telegram) |
| Immich | Server Ubuntu | bridge dedicato (`immich`) | `0.0.0.0:2283/tcp` | `immich.lab.example` | LAN diretta (`2283`) + NPM (quando acceso) |

## Accensione on-demand del Server Ubuntu

Il Server Ubuntu non è sempre acceso: si sveglia con **Wake-on-LAN** (magic packet
inviato in raw ethernet dal Server Debian) e riparte in circa 25 secondi. La
configurazione WoL è progettata su più livelli (BIOS, unit `wol-enp2s0.service`,
drop-in netplan `90-wakeonlan.yaml` e drop-in `wakeonlan.conf`, con nota tecnica di
migrazione a `.link.d/` sull'host). Dettagli e verifica in
[Server Ubuntu/WakeOnLan](../Server%20Ubuntu/WakeOnLan/README.md).

## Componenti non utilizzati

- **DuckDNS** — archiviato: dietro CGNAT un record DNS dinamico non abilita alcun
  accesso in ingresso.
- **wg-easy (WireGuard)** — archiviato: stessa ragione, non c'è un endpoint pubblico
  da raggiungere.
- **Cloudflare Zero Trust Tunnel** — testato e smantellato, non presente nello stack.
- **Open WebUI / Ollama** — stack presente sul Server Ubuntu ma non avviato; il vhost
  NPM `openwebui.lab.example` è ancora configurato senza backend (risponde `502`):
  non in uso, vedi [Archivio](../Archivio/README.md).

## Manutenzione

Watchtower controlla gli aggiornamenti ogni notte alle **04:00 UTC**
(`WATCHTOWER_SCHEDULE=0 0 4 * * *`, senza `TZ` configurata nel container), rimuove le
vecchie immagini dopo l'aggiornamento e usa `DOCKER_API_VERSION=1.40` per la
compatibilità con il demone Docker installato. AdGuard Home gira con
`network_mode: host` (DNS su `53`, UI su `8080` configurata in `AdGuardHome.yaml` per
evitare conflitti con NPM su `80`); NPM e `homelab-dashboard` condividono la rete
Docker `npm_default`, mentre gli altri servizi usano bridge Docker dedicati.
