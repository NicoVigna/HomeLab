[← HomeLab](../../README.md) · [← Server Debian](../README.md)

# Watchtower

Servizio di aggiornamento automatico dei container Docker e pulizia delle immagini obsolete sul **Server Debian** (`192.168.1.40`).

## Ruolo

- Controlla quotidianamente la disponibilità di nuove versioni per le immagini dei container in esecuzione sul Server Debian e li ricrea automaticamente quando rileva un aggiornamento.
- Rimuove le immagini precedenti al termine dell'aggiornamento (`WATCHTOWER_CLEANUP=true`), contenendo la crescita dello spazio occupato sulla eMMC da 58 GB.

## Configurazione

| Voce | Valore |
| --- | --- |
| Immagine | `containrrr/watchtower` |
| Container | `watchtower` (`restart: unless-stopped`) |
| Porte | nessuna |
| Volume | `/var/run/docker.sock:/var/run/docker.sock` |

Variabili d'ambiente:

- `DOCKER_API_VERSION=1.40` — forza una versione API Docker compatibile tra `containrrr/watchtower` e il demone Docker Engine installato sull'host.
- `WATCHTOWER_SCHEDULE=0 0 4 * * *` — esecuzione giornaliera alle **04:00 UTC** (il compose non imposta `TZ` né monta `/etc/localtime`, quindi in Italia corrisponde alle 05:00 CET / 06:00 CEST).
- `WATCHTOWER_CLEANUP=true` — rimuove le vecchie immagini dopo l'aggiornamento.

## Note operative e sicurezza

- **Ambito di aggiornamento:** il compose non imposta modalità opt-in (`WATCHTOWER_LABEL_ENABLE`), quindi Watchtower controlla tutti i container dell'host. L'unica immagine custom locale è `homelab-dashboard:1.0.2` (caricata via `docker load` e non presente su registry pubblici).
- **Accesso al socket Docker:** il montaggio di `/var/run/docker.sock` in lettura/scrittura è necessario per ispezionare e ricreare i container, ma conferisce al container privilegi equivalenti al demone Docker dell'host.
- **Compatibilità upstream:** `containrrr/watchtower` richiede il workaround `DOCKER_API_VERSION=1.40`; la compatibilità va riverificata in occasione di futuri aggiornamenti major di Docker Engine.
- **Log:** il compose non definisce opzioni di rotazione `logging` dedicate sul disco eMMC.

## File

- [docker-compose.yml](docker-compose.yml) — definizione del container
- [Server Debian/README.md](../README.md) — manutenzione e limiti dell'host H24
