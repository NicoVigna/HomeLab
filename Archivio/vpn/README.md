[← HomeLab](../../README.md) · [← Archivio](../README.md)

# wg-easy (WireGuard) — componente archiviato

Il container `wg-easy` (server VPN WireGuard con interfaccia web) non è più utilizzato e non fa parte dello stack attivo.

## Perché è archiviato

La linea Internet del lab è una **TIM FWA dietro CGNAT**: il provider non assegna un IPv4 pubblico e non è possibile configurare port forwarding in ingresso. Senza un endpoint pubblico raggiungibile dall'esterno, un server VPN domestico non può ricevere connessioni.

L'amministrazione remota del lab è gestita in modo asincrono tramite [Hermes Agent](../../Server%20Debian/HermesAgent/Integrazione%20Hermes.md), che apre connessioni uscenti dal Server Debian verso Telegram e WhatsApp.

## Configurazione conservata

Il `docker-compose.yml` e il file `.env.example` restano nel repository solo come riferimento storico:

- **Immagine:** `ghcr.io/wg-easy/wg-easy` (`container_name: wg-easy`, `restart: unless-stopped`)
- **Porte:** `${WG_PORT:-51820}/udp` (tunnel WireGuard) e `${WG_WEB_PORT:-51821}:51821/tcp` (interfaccia web)
- **Volume:** `./config:/etc/wireguard` (escluso da Git)
- **Privilegi e sysctl:** `cap_add: [NET_ADMIN, SYS_MODULE]`, `net.ipv4.ip_forward=1`, `net.ipv4.conf.all.src_valid_mark=1`
- **Variabili richieste (da [.env.example](.env.example)):** `WG_HOST`, `WG_PASSWORD_HASH`, `WG_PORT`, `WG_WEB_PORT`, `WG_DEFAULT_DNS`

## Note tecniche in caso di riutilizzo futuro

- **Escaping dell'hash bcrypt (`WG_PASSWORD_HASH`):** in Docker Compose i caratteri `$` presenti negli hash bcrypt vanno raddoppiati (`$$`) nel file `.env` o nel compose per evitare che vengano interpretati come interpolazione di variabili.
- **Versione dell'immagine:** il compose storico non fissa un tag specifico per `ghcr.io/wg-easy/wg-easy`; prima di un eventuale ripristino conviene pinnare esplicitamente la versione (esistono differenze di configurazione tra major release come `v14` e `v15`).
- **Superficie esposta e privilegi:** prima di rimettere in servizio lo stack su una linea con IP pubblico, limitare l'accesso alla UI web (`51821/tcp`) alla sola LAN o dietro reverse proxy e verificare l'effettiva necessità della capability `SYS_MODULE`.

## File

- [docker-compose.yml](docker-compose.yml) — definizione storica del container
- [.env.example](.env.example) — template sanificato delle variabili d'ambiente
- [Rete/Architettura rete.md](../../Rete/Architettura%20rete.md) — contesto di connettività TIM FWA e CGNAT
