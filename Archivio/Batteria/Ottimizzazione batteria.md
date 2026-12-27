[← HomeLab](../../README.md) · [← Archivio](../README.md)

# Ottimizzazione batteria (TLP) — tentativo archiviato

Tentativo storico di limitare la soglia massima di carica della batteria interna del
Server Debian (HP x2 Detachable 10) tramite TLP. **Esito negativo:** il firmware non
espone alcuna soglia di carica (`charge_control_*_threshold`), quindi TLP non è
installato né in uso in produzione.

## Procedura tentata

Installazione del pacchetto `tlp`:

```bash
sudo apt update && sudo apt install tlp
```

Modifica di `/etc/tlp.conf` provando a impostare le soglie tra 50% e 60%:

```ini
START_CHARGE_THRESH_BAT0=50
STOP_CHARGE_THRESH_BAT0=60
```

Applicazione e abilitazione del servizio:

```bash
sudo tlp start
sudo systemctl enable tlp
```

## Esito (`tlp-stat -b`)

Il controllo con `tlp-stat -b` ha confermato che l'hardware non supporta il controllo
delle soglie di carica (`Plugin: generic`, `Supported features: none available`):

```text
user@host:~$ sudo tlp-stat -b
--- TLP 1.8.0 --------------------------------------------

+++ Battery Care
Plugin: generic
Supported features: none available

+++ Battery Status: BATC
/sys/class/power_supply/BATC/manufacturer = Intel SR 1
/sys/class/power_supply/BATC/model_name = SR Real Battery
/sys/class/power_supply/BATC/cycle_count = 0 (or not supported)
/sys/class/power_supply/BATC/charge_full_design = 4230 [mAh]
/sys/class/power_supply/BATC/charge_full = 3271 [mAh]
/sys/class/power_supply/BATC/charge_now = 3271 [mAh]
/sys/class/power_supply/BATC/current_now = 0 [mA]
/sys/class/power_supply/BATC/status = Full

/sys/class/power_supply/BATC/charge_control_start_threshold = (not available)
/sys/class/power_supply/BATC/charge_control_end_threshold = (not available)
/sys/class/power_supply/BATC/charge_behaviour = (not available)

Charge = 100.0 [%]
Capacity = 77.3 [%]
```

## Note

- Il sistema espone la batteria come `BATC` (non `BAT0` come provato in
  `/etc/tlp.conf`), ma i file sysfs `charge_control_start_threshold`,
  `charge_control_end_threshold` e `charge_behaviour` risultano tutti
  `(not available)` a livello firmware/kernel.
- La capacità residua rilevata in questa prova precedente era `77.3%`; la rilevazione
  aggiornata al 2026-12-27 in [Hardware.md](../../Server%20Debian/Hardware.md) riporta
  `75.2%` (`24.5 Wh` su `32.6 Wh`).
