[← HomeLab](../../README.md) · [← Server Debian](../README.md)

# Integrazione Hermes Agent

L'agente Hermes è il modo con cui amministro il lab da remoto: gira in Docker sul
Server Debian e parla con me su Telegram e WhatsApp. Non serve esporre porte né
tenere una VPN attiva su client sempre connessi: è il container ad aprire la
connessione uscente.

## Problema

Amministrare due server dietro CGNAT TIM FWA (Server Debian, H24, e Server Ubuntu,
acceso solo quando serve) senza accesso in ingresso dall'esterno. Servivano:
esecuzione comandi, ispezione dei container, riavvio dei servizi e accensione del
Server Ubuntu, tutto da controllare a distanza.

## Soluzione

Container `hermes-agent` sul Server Debian (cartella sull'host `~/docker/hermes/`),
con tre livelli di accesso controllati:

1. **Docker locale:** socket Docker montato in lettura/scrittura
   (`/var/run/docker.sock:rw`) per ispezionare e gestire i container dell'host;
   i compose in `/home/user/docker` sono montati nel container per poterli leggere
   e aggiornare (eccezione: `homelab-dashboard`, che vive in `/srv/homelab-dashboard`).
2. **Accesso SSH ai nodi:** una chiave ed25519 dedicata, autorizzata sulle due
   macchine. L'agente non ha sudo con password: sull'host usa il gruppo `docker`,
   sul Server Ubuntu usa l'utente con chiave e `sudo` per i comandi di servizio.
3. **Dashboard del gateway:** porta `9119` legata all'indirizzo LAN del Server Debian
   (`192.168.1.40:9119`) e pubblicata in HTTPS via Nginx Proxy Manager su
   `hermes.lab.example`. Non è esposta su Internet (dietro CGNAT), ma il bind su
   `192.168.1.40` la rende raggiungibile anche direttamente sulla LAN `192.168.1.0/24`
   (scelta necessaria finché NPM inoltra all'IP host); l'API server interno resta su
   `127.0.0.1`.

Configurazione: il bind mount `./hermes-data:/opt/data` (sull'host
`~/docker/hermes/hermes-data/`, fuori da Git) contiene `config.yaml` e `.env` (visti
dal container in `/opt/data/`). L'istanza accetta solo gli utenti in whitelist
(`allow_all_users: false`).

Per l'accensione del Server Ubuntu l'agente usa un helper sull'host (non versionato in
questo repo) che invia il magic packet Wake-on-LAN in raw ethernet dal network
namespace dell'host: il broadcast UDP lanciato dal bridge Docker non raggiunge la LAN
fisica.

## Azione

```bash
# Chiave dedicata dentro il container Hermes
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -N ""

# Autorizzazione sulle macchine della LAN (una per server)
ssh-copy-id -i ~/.ssh/id_ed25519.pub user@192.168.1.40
ssh-copy-id -i ~/.ssh/id_ed25519.pub user@192.168.1.41

# Stato e accensione del Server Ubuntu (wrapper operativo sull'host, fuori da Git)
ubuntu status | wake | shutdown | reboot | ssh
```

Il compose usato è [docker-compose.yml](docker-compose.yml). I segreti (token bot,
chiavi API, credenziali) stanno in `/opt/data/.env` dentro il container
(`./hermes-data/.env` sull'host, permessi 600), mai nel repo.

## Verifica

1. **Socket Docker:** elenco, ispezione e rimozione dei container orfani dall'agente;
   lettura dei compose in `~/docker`.
2. **SSH senza password:** chiave funzionante verso Server Debian e Server Ubuntu;
   comandi di servizio eseguiti sui due host.
3. **Wake-on-LAN:** due cicli reali spegni/sveglia documentati il 2026-11-19,
   risveglio in ~25 s; configurazione persistente documentata in
   [Server Ubuntu/WakeOnLan](../../Server%20Ubuntu/WakeOnLan/README.md).
4. **Dashboard:** raggiungibile su `hermes.lab.example` dalla LAN tramite NPM (e su
   `192.168.1.40:9119` in LAN), nessuna esposizione su Internet.
5. **Compiti schedati:** cron interni (rassegna giornaliera, lint settimanale della
   documentazione) e notifiche del WAN watchdog convogliate su Telegram.
