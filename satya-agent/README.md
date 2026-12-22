# Satya Web-App

Diese Web-App zeigt, welche Erklärungen zu einem Inhalt im Satya-Register auf Celo Sepolia stehen. Mit eigener Wallet und Self Agent ID kannst du auch selbst eine Erklärung abgeben. Was Satya insgesamt ist, steht im [README im Hauptordner](../README.md#deutsch).

Die App stellt fest, **was jemand erklärt hat**. Sie beweist nicht, dass die Erklärung stimmt, und sie erkennt keine KI. Fehlt ein Eintrag, sagt das nichts über den Inhalt.

## Funktionen

- **Inhalt nachschlagen:** Du wählst eine Datei bis 50 MB, fügst einen Text ein oder gibst einen SHA-256-Hash an. Den Hash berechnet dein Browser, und nur er geht an den Server. Die App liest dazu Erklärungen, Zeitpunkte und Widersprüche aus `SatyaCelo`.
- **Selbst erklären:** Du verbindest deine Wallet und gibst deine Self Agent ID an. Die App prüft, ob sie dir gehört und ob der Menschen-Nachweis noch gilt. Erst dann kannst du `declareAsHuman` in deiner Wallet bestätigen. Die App signiert und sendet nichts selbst.
- **Bezahlte Prüfung (x402):** Die App fragt zuerst nur den Preis ab. Betrag, Währung, Netz und Empfänger siehst du vor der Freigabe in der Wallet. Der Inhalt geht erst danach an den Prüfdienst.

**Nutze im Testnetz nur Test-Ausweise.** Jede Erklärung schreibt dein Self-Pseudonym, deine Wallet und deine Agent-ID öffentlich und dauerhaft auf die Blockchain. Mehr dazu unter [Datenschutz](../README.md#deutsch).

## Starten

Du brauchst Node.js 20 oder neuer.

```bash
npm ci
npm run dev
```

Dann öffnest du <http://localhost:3000>. Für den fertigen Build nimmst du `npm run build` und `npm run start`.

## Einstellungen

Ohne eigene Werte liest die App den Vertrag auf Celo Sepolia. Eigene Werte kommen in eine Datei `.env.local`, die Git ignoriert.

| Variable | Wofür |
|---|---|
| `CELO_RPC_URL` | Zugang zum Netz, sonst der öffentliche von Celo Sepolia |
| `NEXT_PUBLIC_SATYA_CELO_ADDRESS` | Adresse eines anderen Registers |
| `NEXT_PUBLIC_CELO_ATTRIBUTION_CODE` | Kennung nach ERC-8021. Ohne sie bleibt der Knopf zum Erklären gesperrt |
| `SATYA_X402_URL` | Adresse des Prüfdienstes für bezahlte Prüfungen, sonst `http://127.0.0.1:8000` |
| `NEXT_PUBLIC_SATYA_X402_PAY_TO_SEPOLIA` | Erlaubter Zahlungsempfänger im Testnetz. Ohne ihn wird keine Zahlung signiert |

Zahlungen im Mainnet sind abgeschaltet. Lass den Schalter `NEXT_PUBLIC_SATYA_MAINNET_X402` aus. Private Schlüssel gehören nie in diese Einstellungen.

| Celo Sepolia (Testnetz) | |
|---|---|
| Chain ID | `11142220` |
| RPC | `https://forno.celo-sepolia.celo-testnet.org` |
| SatyaCelo | [`0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001`](https://celo-sepolia.blockscout.com/address/0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001) |
| Self Agent ID Registry | `0x043DaCac8b0771DD5b444bCC88f2f8BBDBEdd379` |
| Test-USDC für x402 | `0x01C5C0122039549AD1493B8220cABEdD739BC44E` |

## Verträge

Die Solidity-Verträge mit ihren Tests liegen in [`contracts/`](contracts/README.md).

## Demo-Video

- [Video (MP4, 17 Sekunden)](demo-video/satya-demo.mp4)
- [Deutsche Untertitel](demo-video/satya-demo.de.srt)
- [Standbild](demo-video/satya-demo-poster.png)

Das Video vom Oktober 2026 zeigt die echte Oberfläche und einen Eintrag aus dem Testnetz. Während der Aufnahme wurde nichts signiert und nichts bezahlt.

So nimmst du es neu auf. Dafür müssen die App und für die Preisabfrage auch der Prüfdienst laufen, außerdem brauchst du Chromium und FFmpeg:

```bash
python3 -m pip install -r requirements-demo.txt
python3 -m playwright install chromium
SATYA_DEMO_DIR="$PWD/demo-video" python3 scripts/record_demo.py
SATYA_DEMO_DIR="$PWD/demo-video" python3 scripts/render_demo_video.py
```

Ist Chromium schon installiert, setzt du `CHROMIUM_PATH`, zum Beispiel auf `/usr/bin/chromium`.

## Weitere Dokumente

- [`docs/technical-references.md`](docs/technical-references.md): Quellen zu Self und x402, Stand 6. Oktober 2026
- [`docs/SECURITY_BASELINE_2026-10-26.md`](docs/SECURITY_BASELINE_2026-10-26.md): Stand der Abhängigkeiten am 26. Oktober 2026. Seitdem hält Dependabot sie aktuell
- [`docs/archive/hackathon-2026/`](docs/archive/hackathon-2026/README.md): Unterlagen zum Celo-Hackathon. Die Teilnahme wurde am 2. November 2026 aufgegeben
