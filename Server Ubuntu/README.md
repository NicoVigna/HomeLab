[← HomeLab](../README.md)

# Server Ubuntu — app server on-demand

Macchina pensata per i carichi che il Server Debian non può reggere: libreria
fotografica con machine learning su GPU, transcodifica video, gaming e calcoli
pesanti. Sta spento per default e si accende con Wake-on-LAN quando serve.

## Hardware

| Voce | Dettaglio |
| --- | --- |
| Modello | Acer Nitro N50-610 (desktop) |
| CPU | Intel Core i7-10700 — 8 core / 16 thread |
| RAM | 32 GB DDR4 in dual channel |
| GPU | NVIDIA GeForce RTX 2060 6 GB (driver 595.112.07) |
| Storage | NVMe 512 GB (sistema + database Immich) + HDD 2 TB (libreria Immich) |
| Rete | Realtek RTL8168h `enp2s0` Gigabit Ethernet |
| Alimentazione | PSU 500 W 80+ Gold |

## Sistema

- **Ubuntu 26.04.1 LTS** headless, kernel `7.0.0-48-generic`;
- IP statico `192.168.1.41` configurato in netplan (non dipende dal DHCP del
  Server Debian); accesso SSH con chiave ed25519;
- `ssh.socket` e `docker` abilitati all'avvio;
- mount del disco dati difensivo: `/etc/fstab` con
  `defaults,nofail,x-systemd.device-timeout=15` e `fsck.repair=yes` nel cmdline
  del kernel — se l'HDD non monta, il boot prosegue e SSH parte lo stesso;
- driver NVIDIA proprietario `nvidia-driver-595-open` con supporto container
  (NVIDIA Container Toolkit) per GPU passthrough nei compose.

## Immich

Lo stack attivo è **Immich** (libreria foto/video — scheda dedicata in
[Immich/README.md](Immich/README.md)):

| Container | Immagine | Note |
| --- | --- | --- |
| `immich_server` | `ghcr.io/immich-app/immich-server:release` | API e web, porta 2283, GPU per la transcodifica NVENC |
| `immich_machine_learning` | `ghcr.io/immich-app/immich-machine-learning:release-cuda` | modelli IA su GPU NVIDIA |
| `immich_postgres` | `ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0` | database (su NVMe, `/home/user/immich-db`) |
| `immich_redis` | `docker.io/valkey/valkey:9` | cache |

- compose in `/mnt/dati/immich/` ([copia sanificata](Immich/docker-compose.yml)),
  `.env` accanto ([esempio](Immich/.env.example));
- libreria su HDD: `/mnt/dati/immich/library` (~228 GB, ~32.700 asset al
  2026-11-29); database su NVMe: `/home/user/immich-db`;
- raggiungibile su `immich.lab.example` via Nginx Proxy Manager (vhost con
  `location /` dedicato per il WebSocket), più porta `2283` in LAN;
- backup: copia completa della libreria su disco USB esterno 2 TB (228 GB,
  99.866 file verificati a campione) più dump del database con prova di ripristino
  (2026-12-12); il backup **non è ancora schedato**.

Altri compose presenti sull'host ma non avviati (stack Ollama + Open WebUI, server
Minecraft Fabric) sono elencati in [Archivio](../Archivio/README.md).

## Accensione e spegnimento

- **Wake-on-LAN:** configurazione persistente su più livelli (BIOS, unità systemd
  `wol-enp2s0.service`, drop-in netplan e drop-in systemd — vedi nota tecnica in
  [WakeOnLan/](WakeOnLan/README.md)); sveglia in ~25 s dal magic packet;
- **spegnimento:** `shutdown -h` eseguito via SSH (rispetta la chiusura dei
  container da parte di systemd), invocato dal Server Debian o dalla dashboard;
- il Server Debian espone i wrapper `ubuntu status | wake | shutdown | reboot | ssh`
  *(script operativi sull'host, fuori da questo repo)*.

## Punti aperti

- HDD `ST2000DM006` della libreria: 464 settori pendenti (`Current_Pending_Sector`)
  più 464 `Offline_Uncorrectable`, health `PASSED`, numero stabile tra 2026-11-29 e
  2026-12-12; il backup esterno è una fotografia, la schedulazione è da fare;
- UPS non ancora installato: un'interruzione di corrente spegne di colpo il Server
  Ubuntu e il CPE di rete (mentre il Server Debian, avendo batteria interna, regge
  temporaneamente fino a esaurimento).
