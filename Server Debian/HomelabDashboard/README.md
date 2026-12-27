[← HomeLab](../../README.md) · [← Server Debian](../README.md)

# Homelab Dashboard

Dashboard web self-hosted per il lab: accende e spegne il **Server Ubuntu**
(on-demand), elenca i container dei due server con i loro log, dietro login a utente
singolo. Sostituisce i comandi a mano per le operazioni più frequenti.

- **Dove gira:** Server Debian, `/srv/homelab-dashboard`, pubblicata da Nginx Proxy
  Manager su `dash.lab.example` (nessuna porta pubblicata sull'host)
- **Stack:** FastAPI + SQLite, frontend statico vanilla (nessun Node in produzione)
- **Immagine:** `homelab-dashboard:1.0.2`, costruita fuori dal Server Debian (Atom
  troppo lento) e caricata con `docker save | ssh ... docker load`

## Come è fatta

```mermaid
flowchart LR
    lan["LAN 192.168.1.0/24"]
    npm["Nginx Proxy Manager (443, TLS *.lab.example)"]
    app["homelab-dashboard:8000 (uid 10001, read-only, cap_drop ALL)"]
    sock["/var/run/docker.sock (lettura container e log Debian)"]
    ubu["Server Ubuntu 192.168.1.41 (SSH + wrapper power / WoL)"]

    lan -- "HTTPS dash.lab.example" --> npm
    npm -- "Rete Docker npm_default" --> app
    app -- "API Docker (sola lettura applicativa)" --> sock
    app -- "SSH ed25519 + bin/ wrapper" --> ubu
```

## Hardening del container

- utente non privilegiato `10001:10001` con `group_add` del gid docker dell'host (`989`);
- root filesystem in sola lettura (`read_only: true`), `/tmp` su tmpfs da 32 MB;
- `cap_drop: ALL` e `no-new-privileges:true`;
- socket Docker montato con `:ro` — nota tecnica: su Linux `:ro` su un Unix domain
  socket impedisce modifiche al file del socket ma **non** blocca chiamate HTTP
  `POST`/`DELETE` verso l'API Docker; il vincolo di sola lettura è applicativo lato
  dashboard (l'isolamento forzato a livello API richiederebbe un socket proxy);
- healthcheck su `/api/health` ogni 30 s;
- log `json-file` con rotazione (`5m` × 2 file);
- nessuna porta pubblicata: espone solo `8000` sulla rete Docker `npm_default` e si
  raggiunge esclusivamente dal reverse proxy;
- login singolo utente, password salvata come hash argon2id in
  `/srv/homelab-dashboard/secrets/secrets.env` (fuori da Git, insieme alla chiave SSH
  dedicata verso il Server Ubuntu e ai wrapper in `bin/`);
- rate limit sul login: oltre i tentativi falliti risponde `429`.

## File

- [docker-compose.yml](docker-compose.yml) — definizione del container (unico file
  versionato in questo repo);
- `/srv/homelab-dashboard/` sull'host (fuori da Git) — compose in produzione,
  `secrets/`, `ssh/`, `bin/` (wrapper di power e `wol_raw.py`), volume dati `hd_data`
  (statistiche power).

## Verifica eseguita

- riavvio reale del Server Debian: dashboard `200` e container `Up (healthy)` dopo
  ~15 secondi, zero restart, nessun intervento manuale;
- login, rate limit (`429` al 6° tentativo), elenco container coincidente con
  `docker ps -a`, lettura log e spegnimento/accensione del Server Ubuntu dalla
  dashboard, anche con Ubuntu spento;
- unità `hd-bootcheck.service` sull'host *(non versionata in questo repo)*: sonda la
  dashboard via HTTPS dopo ogni avvio e scrive l'esito in `/var/log/hd-bootcheck.log`.
