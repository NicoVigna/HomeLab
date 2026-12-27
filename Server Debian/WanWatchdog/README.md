[← HomeLab](../../README.md) · [← Server Debian](../README.md)

# WAN watchdog

Monitoraggio della linea WAN TIM FWA. Fase 1: **solo osservazione** — misura la
linea, registra le transizioni e manda una notifica Telegram quando cambia qualcosa.
Nessuna azione correttiva automatica (niente riavvio del CPE, niente modifiche ai
servizi).

## Come gira

- unità systemd **sull'host** (non nel container Hermes): `wan-watchdog.timer`
  ogni 60 s (`OnBootSec=90`), `wan-watchdog.service` di tipo `oneshot` che lancia
  `/usr/local/sbin/wan-watchdog.sh --once` e termina (`TimeoutStartSec=45`). Nessun
  demone;
- script in `/usr/local/sbin/wan-watchdog.sh` (root:root 0755), con hardening nel
  service: `ProtectSystem=strict`, `NoNewPrivileges=yes`,
  `CapabilityBoundingSet=CAP_NET_RAW`, `ReadWritePaths=/var/lib/wan-watchdog /var/log`;
- stato e coda di notifica in `/var/lib/wan-watchdog/` (`state` + `pending/`);
- log `/var/log/wan-watchdog.log` (rotazione a 2 MB) più il journal;
- credenziali Telegram in `/etc/wan-watchdog/secret` (root, 600): `TG_TOKEN`,
  `TG_CHAT`, `TG_THREAD` (topic `watchdog` del gruppo HomeLab).

## Cosa misura un ciclo

1. `preflight`: verifica che esistano `ip`, `ping`, `curl`, `dig`, `timeout`, `flock`;
2. `acquire_lock`: `flock` non bloccante, se un ciclo è ancora in corso esce subito;
3. `check_continuity`: dopo un reboot, un buco > 120 s (`GAP_SECONDS=120`) o un salto
   di orologio lo stato diventa `UNKNOWN` (nessuna transizione fantasma al risveglio);
4. sonde: indirizzo IPv4 e default route dell'host, carrier della NIC, gateway
   (ICMP + HTTP sul CPE), WAN (ping verso 4 target, conteggio), probe TCP, DNS
   locale (via AdGuard) e upstream (Google);
5. classificazione con **isteresi a contatori** (`WAN_FAIL_N`, `WAN_OK_N`, …), non
   a tempo: un singolo pacchetto perso non genera un evento;
6. `save_state` write-ahead → `queue_event` → `flush_pending` verso Telegram
   (con fallback DNS: gli IP dei server Telegram sono statici).

```mermaid
flowchart TD
    timer["wan-watchdog.timer (ogni 60 s)"] --> pre["1. preflight (ip, ping, curl, dig, timeout, flock)"]
    pre --> lock{"2. acquire_lock (flock non bloccante)"}
    lock -- "Ciclo già in corso" --> stop["Esce subito"]
    lock -- "Lock acquisito" --> cont{"3. check_continuity (reboot / gap > 120 s / salto clock?)"}
    cont -- "Sì" --> unk["Stato = UNKNOWN"]
    cont -- "No" --> probes["4. Sonde: IPv4/route, NIC carrier, CPE ICMP+HTTP, 4 ping WAN, TCP, DNS"]
    unk --> probes
    probes --> cls["5. Classificazione con isteresi a contatori"]
    cls --> host{"IPv4 e default route OK?"}
    host -- "No" --> s_host["HOST_NET_DOWN"]
    host -- "Sì" --> nic{"Carrier NIC OK? (LAN_FAIL_N=2)"}
    nic -- "No" --> s_lan["LAN_DOWN"]
    nic -- "Sì" --> wan{"WAN raggiungibile? (WAN_FAIL_N=3)"}
    wan -- "No" --> gw{"Gateway vivo? (GW_FAIL_N=3)"}
    gw -- "No" --> s_cpe["CPE_DOWN"]
    gw -- "Sì" --> s_wan["WAN_DOWN"]
    wan -- "Sì" --> deg{"2/4 ping falliti e 0 TCP oppure RTT > 800 ms?"}
    deg -- "Sì" --> s_deg["DEGRADED"]
    deg -- "No" --> mgmt{"Management CPE risponde?"}
    mgmt -- "No" --> s_mgmt["CPE_MGMT_DOWN"]
    mgmt -- "Sì" --> s_up["UP (UP_OK_N=2)"]
    s_host --> save["6. save_state (write-ahead) → queue_event → flush_pending Telegram"]
    s_lan --> save
    s_cpe --> save
    s_wan --> save
    s_deg --> save
    s_mgmt --> save
    s_up --> save
```

## Stati

| Stato | Significato |
| --- | --- |
| `UNKNOWN` | primo avvio, stato corrotto, dopo reboot/buco/salto di orologio |
| `HOST_NET_DOWN` | il server non ha più default route o IPv4 valido |
| `LAN_DOWN` | carrier della NIC a 0 per 2 campioni |
| `CPE_MGMT_DOWN` | WAN ok ma il management del CPE non risponde (bassa priorità) |
| `CPE_DOWN` | WAN giù e gateway muto (ICMP + HTTP) per 3 campioni |
| `WAN_DOWN` | WAN giù ma gateway vivo per 3 campioni |
| `DEGRADED` | WAN raggiungibile ma 2/4 ping falliti e nessun TCP, oppure RTT oltre soglia |
| `UP` | WAN ok per 2 campioni |

La precedenza tra `WAN_DOWN` e `CPE_DOWN`: prima si guarda la WAN, poi lo stato del
gateway (un gateway muto con Internet funzionante non è un "CPE bloccato").

## Riga di comando

```bash
wan-watchdog.sh                # un ciclo
wan-watchdog.sh --once         # idem
wan-watchdog.sh --report 7d    # riepilogo transizioni e durate dal log (7d, 24h, 90m, all)
```

Principali variabili d'ambiente (con default): `GW=192.168.1.1`,
`ADGUARD=192.168.1.40`, `DNS_LOCAL_NAME=<vhost locale>`, `WAN_TARGETS`,
`WAN_TCP`, `STATE_DIR=/var/lib/wan-watchdog`, `LOG=/var/log/wan-watchdog.log`,
`SECRET=/etc/wan-watchdog/secret`, `NOTIFY=1`. Le soglie sono contatori di campioni:
`WAN_FAIL_N=3`, `GW_FAIL_N=3`, `GW_OK_N=2`, `UP_OK_N=2`, `LAN_FAIL_N=2`,
`GAP_SECONDS=120`, `RTT_MAX_MS=800`.

## Installare una modifica

In questo repository sono versionate solo le due unità systemd (`wan-watchdog.service`
e `wan-watchdog.timer`, nella root di questa cartella). Lo script `wan-watchdog.sh` e
la suite di test `test/run-tests.sh` risiedono nella directory sorgente sull'host
(fuori da questo repo).

```bash
# Dalla directory sorgente dello script sull'host (fuori da questo repo):
sudo install -o root -g root -m 0755 wan-watchdog.sh /usr/local/sbin/wan-watchdog.sh

# Da questa cartella del repository (o dalla directory unit/ del sorgente):
sudo install -o root -g root -m 0644 wan-watchdog.service /etc/systemd/system/
sudo install -o root -g root -m 0644 wan-watchdog.timer   /etc/systemd/system/

sudo systemctl daemon-reload
sudo systemctl restart wan-watchdog.timer
systemctl list-timers wan-watchdog.timer
sudo wan-watchdog.sh --once     # un ciclo a mano e guarda il log
```

Test offline (nel sorgente sull'host, fuori da questo repo): la suite
`test/run-tests.sh` (shim di `ping`/`curl`/`dig`/`ip`/`nc` nel PATH, `STATE_DIR` e
`LOG` temporanei, `NOTIFY=0`) copre stati, isteresi, coda di notifica e rotazione; può
girare su una copia della macchina senza toccare lo stato reale.

## Cosa non è coperto (scelte di progetto)

- **Nessuna azione correttiva:** non riavvia il CPE, non tocca AdGuard;
- stato radio del CPE non leggibile senza password admin (scelta: niente credenziali
  CPE in chiaro);
- riavvio del CPE (API Huawei o presa comandata) escluso dalle fasi 2–3.

## File nel repository

- [wan-watchdog.service](wan-watchdog.service) — unità `oneshot` con hardening
- [wan-watchdog.timer](wan-watchdog.timer) — timer ogni 60 s (`OnBootSec=90`)
