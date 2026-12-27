[← HomeLab](../../README.md) · [← Server Debian](../README.md)

# AdGuard Home

Server **DNS locale** e **DHCP** per la rete `192.168.1.0/24`, in esecuzione H24 sul **Server Debian** (`192.168.1.40`).

## Ruolo

- Assegna gli indirizzi IP della LAN via **DHCP** (lease da 24 h) con prenotazioni statiche gestite via API e pool dinamico separato:
  - `192.168.1.50–.59` — postazioni e workstation (lease statici)
  - `192.168.1.60–.65` — IoT: inverter fotovoltaico, boiler, climatizzatori (lease statici)
  - `192.168.1.100–.199` — pool DHCP dinamico (telefoni, ospiti)
- Risolve i nomi locali della LAN tramite **rewrite wildcard** `*.lab.example` → `192.168.1.40`, instradando le richieste dei vhost interni verso Nginx Proxy Manager senza interrogare Internet.
- Filtra le query DNS secondo le liste abilitate.
- Inoltra le richieste esterne verso **upstream cifrati** (DoH Cloudflare, DoT Google e Quad9) in modalità `upstream_mode: parallel`, con fallback DNS in chiaro e server bootstrap.
- Mantiene attiva la **cache ottimistica**, così le risposte già note restano servibili anche in caso di temporanea irraggiungibilità degli upstream.

*(Il Server Debian `192.168.1.40` e il Server Ubuntu `192.168.1.41` hanno indirizzi statici configurati sull'host e non dipendono dal DHCP.)*

## Configurazione

| Voce | Valore |
| --- | --- |
| Immagine | `adguard/adguardhome:latest` |
| Container | `adguardhome` (`restart: unless-stopped`) |
| Rete | `network_mode: host` |
| Porte | `53` (DNS) · `8080` (interfaccia web, definita in `AdGuardHome.yaml`) |
| Accesso HTTPS | `adguard.lab.example` → `192.168.1.40:8080` via Nginx Proxy Manager |
| Percorso sull'host | `~/docker/<servizio>/` (dati persistenti fuori da Git) |

Volumi bind mount:

- `./work:/opt/adguardhome/work` — dati di lavoro, statistiche e filtri (escluso da Git)
- `./conf:/opt/adguardhome/conf` — configurazione runtime `AdGuardHome.yaml`, credenziali e lease DHCP (escluso da Git)

La scelta di `network_mode: host` permette al container di servire DHCP e DNS direttamente sull'interfaccia fisica del Server Debian. L'interfaccia web ascolta su porta `8080` (configurata nel file runtime `./conf/AdGuardHome.yaml`, non versionato) per non entrare in conflitto con Nginx Proxy Manager sulla porta `80`.

## Note operative e sicurezza

- **Esposizione in LAN:** con `network_mode: host` la porta UI `8080` è esposta sull'host nella LAN piatta `192.168.1.0/24`, oltre a essere raggiungibile in HTTPS su `adguard.lab.example`; eventuali restrizioni di bind dell'interfaccia web dipendono da `http.address` in `AdGuardHome.yaml`.
- **Segreti e dati runtime:** `work/`, `conf/` e `AdGuardHome.yaml` restano esclusivamente sull'host e sono esclusi dal repository tramite `.gitignore`.
- **Monitoraggio:** le sonde del [WAN watchdog](../WanWatchdog/README.md) interrogano `192.168.1.40` per verificare la risoluzione DNS locale.
- **Aggiornamenti e log:** il tag `:latest` rientra negli aggiornamenti notturni di [Watchtower](../WatchTower/README.md) (`04:00 UTC`); il compose non imposta limiti `logging` dedicati sul disco eMMC.

## File

- [docker-compose.yml](docker-compose.yml) — definizione del container
- [Rete/Architettura rete.md](../../Rete/Architettura%20rete.md) — indirizzamento LAN, DNS/DHCP e vhost
