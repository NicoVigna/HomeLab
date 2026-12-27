[← HomeLab](../../README.md) · [← Server Ubuntu](../README.md)

# Immich

Libreria foto e video self-hosted con machine learning e transcodifica video su GPU NVIDIA, in esecuzione **on-demand** sul **Server Ubuntu** (`192.168.1.41`).

## Ruolo

- Gestisce la libreria fotografica e video del lab (~228 GB, ~32.700 asset al 2026-11-29) sfruttando la **NVIDIA GeForce RTX 2060 6 GB** (`nvidia-driver-595-open` `595.112.07` + NVIDIA Container Toolkit).
- Gira sul Server Ubuntu acceso solo quando serve via [Wake-on-LAN](../WakeOnLan/README.md) (~25 s al boot); tutti i container dello stack usano `restart: always` e tornano operativi automaticamente all'avvio dell'host.

## Architettura dello stack

Il compose (`name: immich`) deriva da quello ufficiale Immich, esteso con il passthrough GPU NVIDIA su `immich-server` (transcodifica NVENC) e sul tag `-cuda` di `immich-machine-learning`.

| Container | Immagine | Ruolo e risorse |
| --- | --- | --- |
| `immich_server` | `ghcr.io/immich-app/immich-server:${IMMICH_VERSION:-release}` | API e interfaccia web su porta `2283`, GPU NVIDIA (`[gpu, video]`) per NVENC |
| `immich_machine_learning` | `ghcr.io/immich-app/immich-machine-learning:${IMMICH_VERSION:-release}-cuda` | Modelli IA su GPU NVIDIA (`[gpu]`), cache in volume `model-cache:/cache` |
| `immich_postgres` | `ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0` *(digest `@sha256` fissato nel compose)* | Database PostgreSQL con VectorChord/pgvectors (`--data-checksums`, `shm_size: 128mb`) |
| `immich_redis` | `docker.io/valkey/valkey:9` *(digest `@sha256` fissato nel compose)* | Cache Valkey con healthcheck `redis-cli ping` |

## Configurazione e storage

- **Percorso sull'host:** `/mnt/dati/immich/docker-compose.yml` con `.env` accanto (escluso da Git; template sanificato in [.env.example](.env.example)).
- **Separazione su due dischi:**
  - **Libreria media (`UPLOAD_LOCATION`):** `/mnt/dati/immich/library` sull'**HDD 2 TB** (`ST2000DM006`), montato in `/data` su `immich_server`. Il disco è configurato in `/etc/fstab` con `defaults,nofail,x-systemd.device-timeout=15` e `fsck.repair=yes` nel cmdline del kernel.
  - **Database (`DB_DATA_LOCATION`):** `/home/user/immich-db` sull'**NVMe 512 GB**, montato in `/var/lib/postgresql/data`.
  - **Cache ML:** volume Docker nominato `model-cache` montato in `/cache`.
- **Variabili d'ambiente (da [.env.example](.env.example)):** `UPLOAD_LOCATION`, `DB_DATA_LOCATION`, `IMMICH_VERSION` (`release`), `DB_PASSWORD`, `DB_USERNAME` (`postgres`), `DB_DATABASE_NAME` (`immich`), `IMMICH_URL` (`http://192.168.1.41:2283`).
- **Accesso in rete:**
  - HTTPS via [Nginx Proxy Manager](../../Server%20Debian/npm/README.md) su `immich.lab.example` → `192.168.1.41:2283` (vhost con `location /` dedicato per `proxy_http_version 1.1` e header `Upgrade`/`Connection` necessari ai WebSocket);
  - accesso diretto in LAN su `0.0.0.0:2283` (`http://192.168.1.41:2283`).
- **Healthcheck e avvio:** tutti e quattro i container hanno `healthcheck` attivi (`disable: false` / `redis-cli ping`); `immich-server` dichiara `depends_on` verso `redis` e `database`.

## Note operative, backup e stato dischi

> [!WARNING]
> **HDD della libreria con settori pendenti e backup non schedato:** l'HDD `ST2000DM006` che ospita `/mnt/dati/immich/library` segnala **464 settori pendenti** (`Current_Pending_Sector`) e **464** `Offline_Uncorrectable` (stato SMART `PASSED`, numero stabile tra il 2026-11-29 e il 2026-12-12). Il backup esterno su disco USB 2 TB (copia completa 228 GB, 99.866 file verificati a campione + dump del database con prova di ripristino del 2026-12-12) è al momento una fotografia manuale e **non è ancora schedato**.

- **Alimentazione:** il Server Ubuntu non dispone di UPS; un'interruzione di corrente toglie alimentazione all'host senza arresto controllato.
- **Gestione versioni e segreti:** nel compose attuale `IMMICH_VERSION` usa il tag mobile `release` (mentre `postgres` e `valkey` sono bloccati per digest `@sha256`), il file `.env` è montato sia su `immich-server` sia su `immich-machine-learning`, e la porta `2283` è raggiungibile in HTTP diretto sulla LAN oltre che via NPM.

## File

- [docker-compose.yml](docker-compose.yml) — definizione dello stack con passthrough GPU NVIDIA
- [.env.example](.env.example) — template sanificato delle variabili d'ambiente
- [Server Ubuntu/README.md](../README.md) — hardware, sistema e punti aperti dell'host
- [WakeOnLan/README.md](../WakeOnLan/README.md) — accensione on-demand dell'host
- [Rete/Architettura rete.md](../../Rete/Architettura%20rete.md) — vhost NPM e configurazione WebSocket
