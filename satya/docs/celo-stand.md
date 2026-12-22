# Satya auf Celo: Deployment und Messwerte vom Oktober 2026

Dieses Dokument hält den Stand vom 5. Oktober 2026 fest. Am 22. Dezember 2026 wurden überholte
Teile entfernt. Den aktuellen Stand nennt das [README im Hauptordner](../../README.md#deutsch).

Das Projekt hieß bis zum 5. Oktober *Satyagiri* und heißt jetzt **Satya**. Python-Paket,
Verträge, Umgebungsvariablen (`SATYA_*`) und EIP-712-Domänen tragen den neuen Namen.
Der Vertrag wurde als `SatyaCelo` neu deployt und verifiziert; der alte Vertrag
`0x10Eb7811B477304999933544d1eBC0592D5E3B17` ist obsolet. Weil sich die EIP-712-Domäne
von „Satyagiri" auf „Satya" geändert hat, wurden lokale Chain und Testkorpus neu gebaut.

## Deployment im Testnetz (Celo Sepolia, Chain-ID 11142220)

| Was | Adresse / Wert |
|---|---|
| **SatyaCelo** (verifiziert) | `0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001` |
| Explorer | https://celo-sepolia.blockscout.com/address/0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001 |
| Self Agent ID (upstream) | `0x043DaCac8b0771DD5b444bCC88f2f8BBDBEdd379` |
| ERC-8004 Identity (upstream) | `0x8004A818BFB912233c491871b3d84c89A494BD9e` |
| USDC (x402-Asset) | `0x01C5C0122039549AD1493B8220cABEdD739BC44E` |
| x402-Facilitator | https://api.x402.sepolia.celo.org |
| Facilitator-Signer | `0x0d74D5Cefd2e7F24E623330ebE3d8D4cB45fFB48` |
| RPC | https://forno.celo-sepolia.celo-testnet.org |

Mainnet-Gegenstücke: Self Agent ID `0xaC3DF9ABf80d0F5c020C06B04Cced27763355944`, ERC-8004 `0x8004A169FB4a3325136EB29fA0ceB6D2e539a432`, USDC `0xcebA9300f2b948710d2653dD7B07f33A8B32118C`, Facilitator https://api.x402.celo.org.

## Test-Wallets (Schlüssel nicht im Repository)
- Deployer / Dienst-Empfänger: (Adresse nicht veröffentlicht) (1 CELO vom Celo-Faucet)
- Agent-Käufer (zahlt per x402): (Adresse nicht veröffentlicht) (20 USDC vom Circle-Faucet)

## Transaktionen
| Aktion | Tx | Gas |
|---|---|---|
| ERC-8004 `register()` → agentId **453** | `0xd21fa7687f2ea52eae81e17960ce62144ce96d3cf91dc61b10c40dde97c6fd26` | 177 792 |
| Deployment `SatyaCelo` | `0xd64811c255849ad90fa323a72ea1ea3755f668a7dcbcc3210c3bc97f1d572655` | – |
| `declareAsAgent8004()` KI-Bild | `0x77cc7734337f34d7bb6d9739f6e09c6e5164e6fa4f887442d0d96030fedddfa8` | 129 331 |
| x402-Zahlung (0,01 USDC) | `0xc3f8a7eebc67969f51e6c8b43e329b8e91fa3e118413fc8b4ea76d8b65c8e16b` | – |

Gegen den alten Vertrag (noch unter dem Namen Satyagiri): `0x180d8abd…` (declare),
`0x708e915f…` und `0x869e843f…` (x402-Zahlungen). Dienen nur noch als Beleg, dass der
Ablauf mehrfach reproduzierbar war.

Deklarierter Inhalt: `demo/samples/ki_gpt_image.png`, contentHash `0xd7c2d77c62016c1038466eb73df60ae1a01ba8ba2755510bdcbedbeb1dab2364` (echtes gpt-image-2.5-Bild).
Byte-gleich mit `demo/corpus/01_bild_ki_openai_original.png`, daher zeigt Fall 01 im
Testkorpus sowohl den C2PA-Beweis als auch den Celo-Registereintrag.

## x402: das Format, das wirklich funktioniert

Der Celo-Facilitator listet unter `/supported` v1 **und** v2, verifiziert aber nur v1:

- `network` muss der Slug sein (`celo-sepolia`), **nicht** `eip155:11142220`
- `paymentPayload.x402Version` muss `1` sein
- **alle Zahlenfelder der Autorisierung müssen Strings sein** (`"value": "10000"`,
  `validAfter`, `validBefore`); mit Integern antwortet er `invalid_format`
- jede v2-Variante wird mit `unsupported_scheme` abgelehnt

Dokumentiert in `satya/x402.py`, über `X402_VERSION` umschaltbar.

**Abrechnung:** `/settle` verlangt einen Dashboard-API-Schlüssel, der eine Wallet-Signatur
im Browser braucht. Der Dienst nutzt deshalb den direkten EIP-3009-Pfad: er reicht die
signierte Autorisierung des Käufers selbst bei USDC ein und zahlt das Gas
(`X402_SETTLE_KEY`). Mit `X402_API_KEY` schaltet er automatisch auf den Facilitator um.

## Messergebnis auf dem 22-Fälle-Korpus

| | Satya | naiver Detektor |
|---|---|---|
| Aussagen | 9 (41 %) | 16 |
| davon falsch | 1 | 5 |
| falsche KI-Beschuldigung | 0 | 3 |

Der eine Fehler ist Fall 22 (Mallory, verifiziert, lügt). In einem zweiten Lauf sperrt der
Betreiber des lokalen Demo-Registers Mallory, dann sinkt der Fehler auf 0. Der Vertrag auf
Celo hat keine solche Sperre.

## Ein Mensch mit mehreren Wallets (Celo Sepolia)

Im Testnetz gehörten drei Self-Agent-IDs mit zwei Wallets zum selben Nullifier, also zum
selben Test-Ausweis: `sameHuman(1,2) = true`. In einem einfachen Register hätte diese Person
drei Stimmen. Bei Satya hat sie genau eine.

## Code für Celo
- `contracts/src/SatyaCelo.sol` – ohne Admin, an Self Agent ID gebunden
- `contracts/src/interfaces/ISelfAgentRegistry.sol`, `IIdentityRegistry8004.sol`
- `contracts/test/SatyaCelo.t.sol` + `test/mocks/Mocks.sol` – Tests
- `contracts/script/DeployCelo.s.sol`
- `satya/x402.py` – x402-Bezahlschicht (v1, siehe oben), Verify über Celo-Facilitator, Settlement über Facilitator **oder** direkt per EIP-3009
- `satya/celo_ledger.py` – Leser für das On-Chain-Register
- `satya/server.py` – neue Routen `/api/celo/status`, `/api/celo/herkunft/{hash}`, `/api/x402/verify`, `/.well-known/agent.json`
- `demo/celo_flow.py` – End-to-End-Ablauf gegen die Live-Chain

## Dienst starten

Das Startskript verbindet den Dienst mit dem Register auf Celo Sepolia. Läuft dazu eine lokale
Anvil-Chain, verbindet es auch das Demo-Register für den Testkorpus:

```bash
X402_PAY_TO=<deine Wallet-Adresse> bash demo/serve.sh 8000
```

## Offen

- `proveSelfContradiction` kann in Version 1 nie greifen. Der Vertrag lehnt die zweite Erklärung
  desselben Menschen zum selben Inhalt vorher ab. Version 2 muss das lösen.
- Ein Mainnet-Deployment gibt es bewusst nicht.
