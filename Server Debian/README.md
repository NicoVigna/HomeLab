[← HomeLab](../README.md)

# Server Debian — host H24

È il core di rete del lab: sta sempre acceso, consuma poco ed è la prima macchina
che parte dopo un'interruzione. È un 2-in-1 del 2016 riciclato a server headless.

## Hardware

| Voce | Dettaglio |
| --- | --- |
| Modello | HP x2 Detachable 10-p0XX (10.1") |
| CPU | Intel Atom x5-Z8350 — 4 core, 1.44 GHz base / 1.92 GHz burst, x86-64 |
| RAM | 4 GiB (3.73 GiB utilizzabili, ~3.8 GB), nessuno slot libero |
| Storage | 58.24 GiB eMMC (SK Hynix HCG4a2), GPT: `/boot/efi`, `/`, swap 3.01 GiB |
| Rete | adattatore USB Realtek RTL8153 Gigabit Ethernet (l'Ethernet non è integrata); Wi-Fi Intel 3165 integrato, disattivato |
| Alimentazione | sempre collegato alla rete, batteria interna come UPS di fatto |
| Batteria | 32.6 Wh di progetto, capacità attuale 24.5 Wh (~75.2%) |

Rilevazione completa con `inxi -Fxxxa` (seriali, UUID e MAC redatti):
[Hardware.md](Hardware.md). Il tentativo di limitare la carica della batteria con TLP
è storico e sta in
[Archivio/Batteria](../Archivio/Batteria/Ottimizzazione%20batteria.md).

## Sistema

- **Debian GNU/Linux 13 (trixie)** headless, versione 13.8;
- kernel `6.12.118+deb13-amd64`, systemd 257;
- accesso via SSH con chiave ed25519;
- `systemd-journald` persistente (`Storage=persistent`) con limite di dimensione in
  `/etc/systemd/journald.conf.d/50-size.conf` (`SystemMaxUse=500M`,
  `SystemMaxFileSize=50M`, `RuntimeMaxUse=64M`);
- TLP non è in uso (non installato): i limiti di carica della batteria non sono
  supportati da questo hardware, nessun threshold esposto dal firmware. La nota del
  tentativo è in
  [Archivio/Batteria](../Archivio/Batteria/Ottimizzazione%20batteria.md).

## Limiti e regola pratica

La CPU è il collo di bottiglia: Atom x5-Z8350, single-thread molto scarso (PassMark
472) e solo ~1 GiB di RAM disponibile a riposo (3.73 GiB utilizzabili, ~2.74 GiB
usati, swap 3.01 GiB). Regola: **sul Server Debian solo lavoro che sta in meno di
1 GB di RAM e in pochi secondi di CPU**. OCR di massa, LLM locali, transcodifica
video, build di immagini Docker grandi e database con molte scritture vanno sul Server
Ubuntu o altrove. Anche le immagini Docker pesano: stanno sulla eMMC, quindi si
costruiscono altrove e si caricano con `docker load`.

## Servizi Docker

I compose stanno in `~/docker/<servizio>/` sull'host, **tranne `homelab-dashboard` che
vive in `/srv/homelab-dashboard/`**; i file in questo repository sono copie sanificate,
mentre i dati persistenti restano in sottocartelle escluse da Git. Nota sui nomi delle
cartelle sull'host: `Server Debian/HermesAgent/` nel repo corrisponde a
`~/docker/hermes/` sull'host (da cui il bind relativo `../hermes/hermes-data/wiki` in
[Syncthing/docker-compose.yml](Syncthing/docker-compose.yml)).

| Servizio | Scheda | Compose | Porte | Note |
| --- | --- | --- | --- | --- |
| AdGuard Home | [README](AdGuard/README.md) | [docker-compose.yml](AdGuard/docker-compose.yml) | `network_mode: host` (DNS 53, UI 8080) | DHCP, DNS locale, rewrite, upstream cifrati |
| Nginx Proxy Manager | [README](npm/README.md) | [docker-compose.yml](npm/docker-compose.yml) | 80, 443, 81 | reverse proxy, certificato wildcard, vhost in [Architettura rete](../Rete/Architettura%20rete.md) |
| Watchtower | [README](WatchTower/README.md) | [docker-compose.yml](WatchTower/docker-compose.yml) | — | aggiornamento immagini ogni notte alle 04:00 UTC, cleanup |
| Syncthing | [README](Syncthing/README.md) | [docker-compose.yml](Syncthing/docker-compose.yml) | 8384, 22000/tcp+udp, 21027/udp | sincronizzazione P2P del vault documentale (`../hermes/hermes-data/wiki`) |
| Hermes Agent | [Integrazione Hermes](HermesAgent/Integrazione%20Hermes.md) | [docker-compose.yml](HermesAgent/docker-compose.yml) | `192.168.1.40:9119` (LAN) | agente AI, gateway Telegram/WhatsApp, dashboard |
| homelab-dashboard | [README](HomelabDashboard/README.md) | [docker-compose.yml](HomelabDashboard/docker-compose.yml) | nessuna (solo via NPM, rete `npm_default`) | power del Server Ubuntu, container e log dei due host |

Tutti i container hanno `restart: unless-stopped`. L'unica immagine custom è
`homelab-dashboard:1.0.2`, in `/srv/homelab-dashboard`.

## Unità systemd sull'host

| Unità | Cosa fa |
| --- | --- |
| `wan-watchdog.timer` / `.service` | ogni 60 s esegue `/usr/local/sbin/wan-watchdog.sh --once`: misura la WAN (gateway, ping, TCP, DNS) e notifica i cambi di stato su Telegram. Solo osservazione, nessuna azione correttiva. Vedi [WanWatchdog/](WanWatchdog/README.md) |
| `hd-bootcheck.service` | dopo ogni avvio sonda la dashboard via HTTPS e scrive l'esito in `/var/log/hd-bootcheck.log` *(unità presente sull'host, non versionata in questo repo)* |

## Manutenzione

- Watchtower: scan giornaliero alle **04:00 UTC**, aggiorna e rimuove le immagini vecchie.
- Journal: persistente, la dimensione è limitata a 500 MB totali.
- Spazio disco: `/` sta intorno al 29–31% (`15.19 GiB` su `53.12 GiB` secondo `inxi`,
  circa `16 GB` considerando la quota riservata ext4); le immagini Docker e il journal
  sono le voci che crescono di più.
- Aggiornamenti: `apt update && apt full-upgrade` a mano nei giorni di quiete; i
  servizi critici sono tutti in Docker tranne le unità systemd sopra.
