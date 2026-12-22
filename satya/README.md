# Satya Prüfdienst

Dieser Ordner enthält den Prüfdienst von Satya in Python. Er prüft eine Datei oder einen Text und sagt, was sich über die Herkunft belegen lässt. Was Satya insgesamt ist, steht im [README im Hauptordner](../README.md#deutsch).

Ein Urteil ist nur dann sicher, wenn eine haftbare Stelle etwas **kryptografisch überprüfbar erklärt** hat. Fehlt so ein Nachweis, lautet das Urteil `UNBESTIMMT`. Satya rät nicht nach Stil, Wortstatistik oder Wasserzeichen.

## Schnellstart

Du brauchst Python 3.12 oder neuer.

```bash
cd satya
pip install -r requirements.txt

python -m satya pruefen demo/corpus/01_bild_ki_openai_original.png
python -m satya pruefen --text "Beliebiger Text"
python -m satya pruefen demo/corpus/07_foto_unsigniert.jpg --json
```

Als Webseite auf <http://localhost:8000>:

```bash
uvicorn satya.server:app --port 8000
```

Mit Verbindung zum Celo-Register im Testnetz. Die Adresse ist der Empfänger für bezahlte Anfragen. Ohne weitere Einstellungen nimmt der Dienst keine Zahlung an, er nennt nur den Preis:

```bash
X402_PAY_TO=<deine Wallet-Adresse> bash demo/serve.sh 8000
```

## Urteile

| Urteil | Sicher | Grundlage |
|---|---|---|
| `KI_NACHGEWIESEN` | ja | C2PA-Signatur eines KI-Anbieters auf der offiziellen Vertrauensliste, Registereintrag eines KI-Anbieters oder ehrliches Siegel „mit KI“ |
| `MENSCH_BEZEUGT` | ja | Siegel oder Registereintrag eines verifizierten Menschen im lokalen Demo-Register |
| `KAMERA_NACHGEWIESEN` | ja | C2PA-Signatur eines vertrauenswürdigen Aufnahmegeräts |
| `WIDERSPRUCH` | nein | Gültige Nachweise widersprechen sich |
| `HERKUNFT_GEBROCHEN` | nein | Inhalt nach der Signatur verändert |
| `UNBESTIMMT` | nein | Kein überprüfbarer Nachweis |

„Sicher“ heißt: Es ist sicher, wer etwas erklärt hat. Es heißt nicht, dass die Erklärung wahr ist.

## Zwei Register

Der Dienst kennt zwei Register. Nur das ältere fließt bisher in das Urteil ein.

| Register | Wer gilt als Mensch? | Rolle im Dienst |
|---|---|---|
| `SatyaCelo` im Testnetz Celo Sepolia | Wer sich mit Self Agent ID ausgewiesen hat | Einträge werden neben dem Urteil angezeigt, ändern es aber nicht |
| `SatyaRegistry` auf einer lokalen Demo-Chain | Wer ein HMN-Credential hat, das war die frühere eigene Lösung | Einträge und Siegel fließen in das Urteil ein |

Das HMN-Credential liegt im Repository `human-token`, das nicht öffentlich ist. `demo/run_demo.sh` baut die ganze Demo mit lokaler Chain und läuft deshalb nur dort, wo auch `human-token` liegt. Das Ziel für Version 2 ist, dass Self diese Rolle übernimmt.

| Celo Sepolia (Testnetz) | |
|---|---|
| `SatyaCelo` | [`0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001`](https://celo-sepolia.blockscout.com/address/0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001), Quellcode verifiziert |
| Self Agent ID | `0x043DaCac8b0771DD5b444bCC88f2f8BBDBEdd379` |
| ERC-8004 | `0x8004A818BFB912233c491871b3d84c89A494BD9e`, Satya hat die Agent-ID **453** |

Einzelheiten stehen in [`docs/Satya-Celo.md`](docs/Satya-Celo.md).

## Texte versiegeln

Mit einem verbundenen Demo-Register (`SATYA_RPC` und `SATYA_REGISTRY`) kannst du Texte versiegeln und verankern. Den privaten Schlüssel übergibst du nur über die Variable `SATYA_KEY`, nie auf der Kommandozeile:

```bash
python -m satya siegeln aufsatz.txt --ki 0      # 0 = ohne KI, 1 = mit KI-Unterstützung, 2 = KI-generiert
python -m satya verankern aufsatz.versiegelt.txt
```

## Tests

```bash
python -m pytest
```

Die Vertragstests liegen in [`satya-agent/contracts/`](../satya-agent/contracts/README.md). GitHub führt alle Tests bei jeder Änderung und einmal pro Woche aus.

## Ergebnis auf dem Testkorpus

Der Korpus in `demo/corpus/` hat 22 Fälle mit bekannter Wahrheit: echte KI-Bilder und KI-Texte, echte Fotos, gemeinfreie Texte und gezielte Fälschungen. Die Messung stammt vom Oktober 2026.

- Satya fällt 9 sichere Urteile, davon ist **eines falsch**. In diesem Fall lügt eine verifizierte Person („Mallory“).
- Kein menschlicher Inhalt wurde als KI eingestuft.
- Ein einfacher Detektor, der jedem Indiz glaubt, antwortet 16-mal und liegt 5-mal falsch. Dreimal beschuldigt er dabei ein echtes Foto.
- In einem zweiten Lauf sperrt der Betreiber der Demo Mallory. Danach ist kein sicheres Urteil mehr falsch. Das zeigt die Wirkung einer Sperre, aber es löst das Problem der Lüge nicht.

Der Korpus ist klein und selbst gebaut. Er sagt nichts über die allgemeine Genauigkeit. Die Herkunft der Testfotos steht in [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md).

## Aufbau

```
satya/          Python-Paket
  verdict.py        Urteil, nur Beweise entscheiden
  engine.py         führt alle Prüfungen zusammen
  c2pa_check.py     C2PA gegen die offizielle Vertrauensliste (trust/)
  seal.py           Siegel für Texte und Dateien (EIP-712)
  ledger.py         Demo-Register SatyaRegistry mit HMN
  celo_ledger.py    liest SatyaCelo
  x402.py           Bezahlung je Anfrage
  purchases.py      Ausgabengrenzen und Belege für zugekaufte Signale
  server.py, cli.py Web-API und Kommandozeile
web/            Webseite des Prüfdienstes
demo/           Testkorpus, Demo-Zertifikate, Skripte
tests/          Tests mit pytest
docs/           Konzept und Hintergrund
contracts       Verweis auf ../satya-agent/contracts
```

## Sicherheit

Die Demo-Zertifikate, die Anvil-Schlüssel und der Endpunkt `/api/demo/siegeln` sind nur für die Vorführung da und dürfen nie im echten Betrieb laufen. Die privaten Schlüssel der Demo-Zertifikate liegen nicht im Repository. Neue erzeugst du mit `python demo/make_demo_ca.py`.

Vor einem echten Einsatz braucht es eine unabhängige Prüfung der Verträge und eine Datenschutz-Folgenabschätzung.
