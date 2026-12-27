# HomeLab

Documentazione tecnica e portfolio del mio home lab: due server Linux in casa e la
rete che li collega. Un host sempre acceso (H24) di basso consumo gestisce i servizi
di rete; un app server acceso on-demand con GPU gestisce i carichi pesanti.

Il progetto raccoglie configurazione, motivazioni tecniche, procedure operative e
verifiche. L'obiettivo è documentare un ambiente reale e mantenibile, non soltanto
elencare i container attivi.

## Architettura in breve

| Host | Hardware | Sistema | Ruolo | Stato |
| --- | --- | --- | --- | --- |
| **Server Debian** | HP x2 Detachable 10, Intel Atom x5-Z8350, 4 GB RAM, 58 GB eMMC | Debian 13 (trixie) headless | Core di rete: AdGuard Home (DNS + DHCP), Nginx Proxy Manager, Watchtower, Syncthing, Hermes Agent, homelab-dashboard, WAN watchdog | Sempre acceso (H24) |
| **Server Ubuntu** | Acer Nitro N50-610, Intel Core i7-10700, 32 GB RAM, GeForce RTX 2060 6 GB, NVMe 512 GB + HDD 2 TB | Ubuntu 26.04.1 LTS headless | App server on-demand: Immich (libreria foto con GPU), carichi pesanti | Acceso via Wake-on-LAN quando serve |

- [Server Debian/](Server%20Debian/README.md) — hardware, servizi Docker, unità systemd dell'host H24
- [Server Ubuntu/](Server%20Ubuntu/README.md) — Immich, GPU, Wake-on-LAN, resilienza e backup
- [Rete/Architettura rete.md](Rete/Architettura%20rete.md) — connettività, indirizzamento, DNS/DHCP, reverse proxy
- [Archivio/](Archivio/README.md) — configurazioni non più attive, conservate come riferimento storico

## Come funziona l'accesso ai servizi

Tutto resta in rete locale: la linea Internet è una TIM FWA dietro CGNAT, quindi non
esiste un IP pubblico né port forwarding. AdGuard Home assegna gli indirizzi via DHCP
e risolve un dominio locale interno (`*.lab.example`); Nginx Proxy Manager riceve le
richieste HTTP/HTTPS sulla LAN, termina TLS con un certificato wildcard e le inoltra
ai servizi interni. Il Server Ubuntu viene svegliato dal Server Debian con un magic
packet Wake-on-LAN solo quando serve; ogni servizio è raggiungibile per nome, senza
esporre porte su Internet.

```mermaid
flowchart LR
    inet["Internet - TIM FWA (CGNAT, nessun IP pubblico)"]
    cpe["CPE TIM (192.168.1.1)"]
    lan["Client LAN (192.168.1.0/24)"]
    tg["Telegram / WhatsApp"]

    subgraph deb["Server Debian - 192.168.1.40 (H24)"]
        adg["AdGuard Home (DNS 53, DHCP, *.lab.example)"]
        npm["Nginx Proxy Manager (80/443 TLS wildcard)"]
        dash["homelab-dashboard (rete npm_default:8000)"]
        hermes["Hermes Agent (9119 + connessione uscente)"]
        aux["Syncthing, Watchtower, WAN watchdog"]
    end

    subgraph ubu["Server Ubuntu - 192.168.1.41 (on-demand)"]
        immich["Immich (2283, RTX 2060 NVENC/CUDA)"]
    end

    inet <--> cpe
    cpe <--> lan
    lan -- "DNS / DHCP" --> adg
    lan -- "HTTPS *.lab.example" --> npm
    npm --> adg
    npm --> dash
    npm --> hermes
    npm -- "Proxy + WebSocket" --> immich
    dash -- "WoL / SSH power" --> ubu
    hermes -- "WoL / SSH" --> ubu
    hermes -- "Uscente" --> tg
    aux -. "Notifiche WAN" .-> tg
```

## Servizi

| Servizio | Host | Stato | Scopo | Scheda | Configurazione |
| --- | --- | --- | --- | --- | --- |
| AdGuard Home | Server Debian | Attivo | DHCP, DNS locale, filtraggio e upstream cifrati | [README](Server%20Debian/AdGuard/README.md) | [docker-compose.yml](Server%20Debian/AdGuard/docker-compose.yml) |
| Nginx Proxy Manager | Server Debian | Attivo | Reverse proxy e certificati TLS | [README](Server%20Debian/npm/README.md) | [docker-compose.yml](Server%20Debian/npm/docker-compose.yml) |
| Watchtower | Server Debian | Attivo | Aggiornamento automatico (04:00 UTC) e pulizia immagini | [README](Server%20Debian/WatchTower/README.md) | [docker-compose.yml](Server%20Debian/WatchTower/docker-compose.yml) |
| Syncthing | Server Debian | Attivo | Sincronizzazione P2P del vault documentale | [README](Server%20Debian/Syncthing/README.md) | [docker-compose.yml](Server%20Debian/Syncthing/docker-compose.yml) |
| Hermes Agent | Server Debian | Attivo | Agente AI per amministrazione remota asincrona (Telegram/WhatsApp) | [Integrazione Hermes](Server%20Debian/HermesAgent/Integrazione%20Hermes.md) | [docker-compose.yml](Server%20Debian/HermesAgent/docker-compose.yml) |
| homelab-dashboard | Server Debian | Attivo | Dashboard web: accensione/spegnimento del Server Ubuntu, container e log | [README](Server%20Debian/HomelabDashboard/README.md) | [docker-compose.yml](Server%20Debian/HomelabDashboard/docker-compose.yml) |
| WAN watchdog | Server Debian | Attivo | Monitoraggio della linea WAN con notifiche, sola osservazione | [README](Server%20Debian/WanWatchdog/README.md) | [service](Server%20Debian/WanWatchdog/wan-watchdog.service) · [timer](Server%20Debian/WanWatchdog/wan-watchdog.timer) |
| Immich | Server Ubuntu | Attivo on-demand | Libreria foto/video con machine learning e transcodifica su GPU | [README](Server%20Ubuntu/Immich/README.md) | [docker-compose.yml](Server%20Ubuntu/Immich/docker-compose.yml) |

Alcuni componenti non sono più usati e stanno in [Archivio/](Archivio/README.md): wg-easy
(VPN WireGuard), DuckDNS, la nota sul tentativo TLP per la batteria, lo stack Open
WebUI/Ollama e il server Minecraft Fabric (entrambi presenti sul Server Ubuntu ma non
avviati). Un tunnel Cloudflare Zero Trust è stato testato e smantellato; non fa parte
dello stack attivo.

## Stato operativo e punti aperti

- **HDD libreria Immich (`ST2000DM006`):** 464 `Current_Pending_Sector` e 464
  `Offline_Uncorrectable` (health `PASSED`, conteggio stabile tra 2026-11-29 e
  2026-12-12) — vedi [Server Ubuntu](Server%20Ubuntu/README.md#punti-aperti).
- **Backup Immich:** copia completa su USB esterno da 2 TB e dump del database con
  prova di ripristino eseguiti il 2026-12-12, ma **non ancora schedati**.
- **UPS:** non ancora installato; un'interruzione di corrente spegne di colpo il
  Server Ubuntu e il CPE di rete (il Server Debian regge temporaneamente grazie alla
  batteria interna).
- **Vhost orfano in NPM:** `openwebui.lab.example` è ancora configurato senza backend
  (risponde `502`) ed è da rimuovere o riattivare — vedi [Archivio](Archivio/README.md).
- **Drop-in Wake-on-LAN (`systemd-networkd`):** `wakeonlan.conf` usa `[Network]`/`WakeOnLan=`
  in `.network.d/` (chiave ignorata da `systemd-networkd`); va migrato in `.link.d/`
  sull'host (oggi la persistenza è garantita da netplan e `wol-enp2s0.service`) — vedi
  [WakeOnLan](Server%20Ubuntu/WakeOnLan/README.md).

## Sicurezza e privacy

I file `.env`, i segreti e i dati persistenti dei container sono esclusi da Git tramite
[.gitignore](.gitignore). Prima di pubblicare qualsiasi modifica si verifica che non
contenga token, password, hash, domini personali, indirizzi IP pubblici, chiavi private,
seriali, UUID o indirizzi MAC. La validazione di sintassi YAML/Compose, unità systemd,
link interni e regole di sanificazione è automatizzata da
[scripts/validate.sh](scripts/validate.sh) ed eseguita in CI tramite
[.github/workflows/ci.yml](.github/workflows/ci.yml).

Questo repository è **sanificato**: il dominio reale è sostituito da `*.lab.example`,
i percorsi utente da `/home/user`, gli identificativi hardware da `[REDACTED]`.
Le configurazioni restano fedeli a quelle in produzione salvo questi placeholder.

## Competenze documentate

- **Amministrazione Linux:** due host headless (Debian 13 e Ubuntu 26.04.1), ottimizzazione di un sistema a basso consumo su eMMC, gestione dell'accensione on-demand con Wake-on-LAN.
- **Containerizzazione:** Docker e Docker Compose (compose di ogni servizio versionati qui), container hardened (`homelab-dashboard`: utente non privilegiato, rootfs read-only, `cap_drop: ALL`, `no-new-privileges`), aggiornamenti automatici con Watchtower.
- **Networking e DNS:** DHCP e DNS locale con AdGuard Home, rewrite locali, upstream cifrati DoH/DoT; reverse proxy con Nginx Proxy Manager e certificato wildcard Let's Encrypt via DNS challenge.
- **Servizi applicativi:** Immich con PostgreSQL/VectorChord, machine learning su GPU NVIDIA e transcodifica NVENC; database e libreria su dischi separati.
- **Affidabilità:** mount difensivi all'avvio (`nofail`), fsck riparativo, accesso SSH con chiave, Wake-on-LAN con configurazione persistente multi-livello.
- **Automazione e monitoraggio:** unità systemd per WAN watchdog e verifica post-boot della dashboard, dashboard web FastAPI, agente Hermes.
- **Sicurezza:** separazione netta tra configurazione versionata e segreti, sanificazione dei dati e validazione automatica prima del push, chiavi dedicate e accessi minimi.

## Metodo di lavoro

Le integrazioni e gli interventi operativi più articolati sono documentati seguendo lo
schema:

- **Problema:** la necessità tecnica o il guasto.
- **Soluzione:** la configurazione o l'architettura adottata.
- **Azione:** il comando o il file esatto.
- **Verifica:** come è stata testata e confermata.

Ogni servizio o componente ha la propria cartella con i file di configurazione
(`docker-compose.yml`, `.env.example`, unità systemd o drop-in netplan) e una scheda di
documentazione dedicata; gli aggiornamenti di stato sono tracciati nella cronologia Git.
