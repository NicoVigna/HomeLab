[← HomeLab](../../README.md) · [← Server Debian](../README.md)

# Syncthing

Servizio di sincronizzazione P2P del vault documentale sul **Server Debian** (`192.168.1.40`, H24).

## Ruolo

- Sincronizza in modalità peer-to-peer il vault documentale (`wiki`) tra i dispositivi personali e il Server Debian.
- Scrive il vault direttamente nella sottocartella dati condivisa con [Hermes Agent](../HermesAgent/Integrazione%20Hermes.md), mantenendo i documenti aggiornati e disponibili sull'host sempre acceso.

## Configurazione

| Voce | Valore |
| --- | --- |
| Immagine | `syncthing/syncthing:latest` |
| Container | `syncthing` (`restart: unless-stopped`) |
| Utente | `PUID=1000`, `PGID=1000` |
| Porte sull'host | `8384/tcp` (UI web) · `22000/tcp` e `22000/udp` (sync) · `21027/udp` (local discovery) |

Volumi bind mount (entrambi esclusi da Git):

- `./config:/var/syncthing/config` — configurazione, chiavi dispositivo e indice di Syncthing
- `../hermes/hermes-data/wiki:/var/syncthing/wiki` — vault documentale condiviso con Hermes Agent

## Note operative e sicurezza

- **Mappatura cartelle host vs repository:** il bind mount relativo `../hermes/hermes-data/wiki` rispecchia la struttura reale sull'host (`~/docker/hermes/hermes-data/wiki`), mentre in questo repository la cartella di Hermes Agent è denominata [`HermesAgent/`](../HermesAgent/Integrazione%20Hermes.md).
- **Condivisione con Hermes Agent:** il vault sincronizzato risiede dentro il volume dati montato da `hermes-agent` (`/opt/data`), quindi modifiche sincronizzate da altri dispositivi diventano immediatamente leggibili dal container dell'agente.
- **Accesso alla GUI (`8384/tcp`):** non è configurato un vhost in Nginx Proxy Manager; la porta `8384` è esposta direttamente in LAN (`192.168.1.0/24`).
- **Discovery locale (`21027/udp`):** il container gira in rete Docker bridge (non `network_mode: host`), per cui il broadcast UDP per il local discovery può avere efficacia limitata sulla LAN fisica.
- **Aggiornamenti e log:** l'immagine usa il tag `:latest` ed è inclusa negli aggiornamenti automatici di [Watchtower](../WatchTower/README.md) (`04:00 UTC`); il compose non imposta limiti di rotazione `logging` dedicati.

## File

- [docker-compose.yml](docker-compose.yml) — definizione del container
- [Integrazione Hermes.md](../HermesAgent/Integrazione%20Hermes.md) — agente con cui è condiviso il vault `wiki`
