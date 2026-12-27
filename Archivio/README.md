[← HomeLab](../README.md)

# Archivio

Configurazioni non più attive, tenute come riferimento storico. Non fanno parte
dello stack in produzione.

| Cartella / voce | Cos'era | Perché è qui |
| --- | --- | --- |
| [Duckdns](Duckdns/README.md) | aggiornamento del record DNS dinamico | dietro CGNAT TIM FWA un record dinamico non abilita alcun accesso in ingresso |
| [vpn](vpn/README.md) | wg-easy, VPN WireGuard con interfaccia web | stessa ragione: senza endpoint pubblico non c'è un server da raggiungere |
| [Batteria](Batteria/Ottimizzazione%20batteria.md) | tentativo di limitare la carica della batteria del Server Debian con TLP | limiti di carica non supportati dal firmware, TLP non installato |
| Open WebUI + Ollama | stack di chat/LLM locale sul Server Ubuntu (`~/rag/`), compose presente ma non avviato; il vhost `openwebui.lab.example` in NPM è configurato ma senza backend (502) | non in uso |
| Minecraft Fabric | server di gioco sul Server Ubuntu (`~/Minecraft 26.1.2/`), compose presente ma non avviato | non in uso |

Un tunnel Cloudflare Zero Trust è stato testato e poi smantellato; non è mai stato
versionato e non fa parte di questo archivio.
