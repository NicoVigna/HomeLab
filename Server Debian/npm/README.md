[← HomeLab](../../README.md) · [← Server Debian](../README.md)

# Nginx Proxy Manager

Reverse proxy HTTP/HTTPS e terminazione TLS per la rete locale, in esecuzione H24 sul **Server Debian** (`192.168.1.40`).

## Ruolo

- Pubblica i servizi interni del lab per nome sotto `*.lab.example` senza esporre porte su Internet (linea TIM FWA dietro CGNAT, nessun IPv4 pubblico né port forwarding).
- Gestisce un certificato wildcard Let's Encrypt `*.lab.example` ottenuto tramite **DNS challenge Cloudflare** con un token API dotato dei soli permessi di zona, consentendo emissione e rinnovo automatici anche senza accesso HTTP in ingresso dall'esterno.

## Configurazione

| Voce | Valore |
| --- | --- |
| Immagine | `jc21/nginx-proxy-manager:latest` |
| Container | `nginx-proxy-manager` (`restart: unless-stopped`) |
| Porte sull'host | `80/tcp` (HTTP), `443/tcp` (HTTPS), `81/tcp` (UI di amministrazione) |
| Rete Docker | `npm_default` (creata dal compose; usata come `external` da `homelab-dashboard`) |
| DNS del container | `1.1.1.1`, `8.8.8.8` |
| Healthcheck | `curl -fsSI http://127.0.0.1:81/ \|\| exit 1` (`interval: 1h`, `timeout: 10s`, `retries: 3`, `start_period: 30s`) |

Volumi bind mount (esclusi da Git):

- `./data:/data` — database applicativo e configurazione dei proxy host
- `./letsencrypt:/etc/letsencrypt` — certificati e chiavi private TLS

### Proxy host attivi

| Vhost | Destinazione | Servizio | Note |
| --- | --- | --- | --- |
| `adguard.lab.example` | `192.168.1.40:8080` | [AdGuard Home](../AdGuard/README.md) | DNS/DHCP |
| `dash.lab.example` | `homelab-dashboard:8000` | [Homelab Dashboard](../HomelabDashboard/README.md) | rete Docker `npm_default`, nessuna porta host |
| `hermes.lab.example` | `192.168.1.40:9119` | [Hermes Agent](../HermesAgent/Integrazione%20Hermes.md) | dashboard del gateway |
| `immich.lab.example` | `192.168.1.41:2283` | [Immich](../../Server%20Ubuntu/Immich/README.md) | `location /` personalizzato (`proxy_http_version 1.1` + `Upgrade`/`Connection` per WebSocket) |

È presente anche un vhost ereditato `openwebui.lab.example` configurato in NPM ma privo di backend attivo (risponde `502`), poiché lo stack Open WebUI + Ollama sul Server Ubuntu non è avviato (vedi [Archivio](../../Archivio/README.md)).

## Note operative e sicurezza

- **Interfaccia admin (`81/tcp`):** pubblicata in chiaro (HTTP) sulla LAN piatta `192.168.1.0/24`; i dati sensibili (database NPM, token API Cloudflare e chiavi TLS) restano in `./data` e `./letsencrypt`, fuori dal repository.
- **Dipendenza sulla rete `npm_default`:** [homelab-dashboard](../HomelabDashboard/README.md) si collega a `npm_default` come rete `external` per restare raggiungibile solo dal reverse proxy; il nome della rete dipende dal nome della cartella del progetto (`npm`).
- **Resolver DNS espliciti:** il compose imposta `1.1.1.1` e `8.8.8.8` direttamente sul container (bypassa AdGuard per la risoluzione interna del container).
- **Aggiornamenti, healthcheck e log:** il tag `:latest` rientra negli aggiornamenti notturni di [Watchtower](../WatchTower/README.md) (`04:00 UTC`); l'healthcheck ha intervallo di `1h` e il compose non definisce limiti di rotazione `logging` dedicati.

## File

- [docker-compose.yml](docker-compose.yml) — definizione del container
- [Rete/Architettura rete.md](../../Rete/Architettura%20rete.md) — configurazione DNS, vhost e TLS
