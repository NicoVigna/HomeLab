[← HomeLab](../../README.md) · [← Server Ubuntu](../README.md)

# Wake-on-LAN sul Server Ubuntu

Il Server Ubuntu si accende on-demand con un magic packet inviato dal Server
Debian. La configurazione è progettata per sopravvivere ai riavvii, a
`netplan apply` e alle riconfigurazioni del link su `enp2s0`.

| Livello | File | Cosa fa |
| --- | --- | --- |
| BIOS | Acer (AMI Aptio) → *Power Management Setup* | `Power On by Onboard LAN` = Enabled, `Deep Power Off Mode` = Disabled, `Wake on PME` |
| systemd (host) | [wol-enp2s0.service](wol-enp2s0.service) → `/etc/systemd/system/` | `ethtool -s enp2s0 wol g` a ogni avvio (`RemainAfterExit=yes`) |
| netplan | [90-wakeonlan.yaml](90-wakeonlan.yaml) → `/etc/netplan/` (`chmod 600`) | `wakeonlan: true` su `enp2s0` (genera `/run/systemd/network/10-netplan-enp2s0.link`) |
| drop-in systemd *(da migrare)* | [10-netplan-enp2s0.network.d/wakeonlan.conf](10-netplan-enp2s0.network.d/wakeonlan.conf) → `/etc/systemd/network/10-netplan-enp2s0.network.d/` | Vedi nota tecnica sotto |

NIC: Realtek RTL8168h `enp2s0` (driver `r8169`), `Supports Wake-on: pumbg`,
`Wake-on: g`.

> [!NOTE]
> **Permessi netplan:** `/etc/netplan/90-wakeonlan.yaml` sull'host richiede permessi
> restrittivi (`chmod 600`) per evitare avvisi o rifiuti da parte di `netplan`.

> [!WARNING]
> **Nota tecnica su `wakeonlan.conf` (da migrare in `.link.d/` sull'host):** il file
> versionato in `10-netplan-enp2s0.network.d/wakeonlan.conf` rispecchia fedelmente
> quanto presente oggi sull'host (`[Network]` / `WakeOnLan=magic`), ma `WakeOnLan=`
> è una chiave di `systemd.link(5)` (sezione `[Link]`, gestita da `systemd-udevd`),
> non di `systemd.network(5)`: `systemd-networkd` ignora questa chiave. Oggi la
> persistenza di `Wake-on: g` è garantita dai livelli funzionanti (BIOS,
> `90-wakeonlan.yaml` via `.link` generato da netplan e `wol-enp2s0.service`).
> Intervento pianificato sull'host: spostare il drop-in in
> `/etc/systemd/network/10-netplan-enp2s0.link.d/wakeonlan.conf` con sezione `[Link]`
> e riallineare il repo.

## Ciclo di accensione e spegnimento on-demand

```mermaid
sequenceDiagram
    actor U as Utente (LAN o remoto)
    participant D as Server Debian (192.168.1.40)
    participant W as Network namespace host (wol_raw.py)
    participant N as NIC enp2s0 (RTL8168h, Wake-on g)
    participant S as Server Ubuntu (192.168.1.41)

    U->>D: Richiesta accensione (dash.lab.example o Hermes Telegram/WhatsApp)
    Note over D,W: Il broadcast UDP dal bridge Docker non raggiunge la LAN fisica
    D->>W: docker run --network=host + wol_raw.py
    W->>N: Magic packet raw Ethernet (LAN 192.168.1.0/24)
    N->>S: Wake-on-LAN (BIOS + persistenza netplan / wol-enp2s0.service)
    S-->>D: Boot completo in ~25 s (SSH + Immich)
    U->>S: Uso Immich via NPM (immich.lab.example) o LAN porta 2283
    U->>D: Richiesta spegnimento (dashboard o Hermes)
    D->>S: SSH ed25519 → shutdown -h (chiusura pulita container via systemd)
```

## Nota sul magic packet

Il broadcast UDP lanciato dal bridge Docker del container Hermes **non** raggiunge
la LAN fisica: l'agente invia il frame Wake-on-LAN in raw ethernet dal network
namespace dell'host (`docker run --network=host` + script `wol_raw.py`, residente sul
Server Debian e fuori da questo repo). Il Server Ubuntu risponde in circa 25 secondi
dal magic packet.

## Verifica

- `ethtool enp2s0 | grep Wake-on` → `g` dopo ogni riavvio e dopo `netplan apply`
  (prima del fix tornava a `d`);
- due cicli reali spegni/sveglia il 2026-11-19, con il server spento da
  `shutdown -h` e riacceso da WoL;
- `wol-enp2s0.service` `enabled` e attivo, `Wake-on: g` confermato a valle.
