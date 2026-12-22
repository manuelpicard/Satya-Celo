# Satya Verträge

Hier liegen die Solidity-Verträge von Satya mit ihren Tests. Alle eigenen Verträge stehen unter der [MIT-Lizenz](../../LICENSE). Keiner davon wurde unabhängig geprüft.

| Vertrag | Zweck | Stand |
|---|---|---|
| `src/SatyaCelo.sol` | Register für Erklärungen, gebunden an Self Agent ID, ohne Admin | Läuft im Testnetz Celo Sepolia unter [`0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001`](https://celo-sepolia.blockscout.com/address/0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001) |
| `src/credentials/SatyaHumanSBT.sol` | Nicht übertragbarer Nachweis „verifizierter Mensch“ (ERC-5192) | Getestet, nicht veröffentlicht |
| `src/SatyaRegistry.sol` | Früheres Register mit eigenem HMN-Credential und Betreiber | Nur für die lokale Demo |
| `src/currency/` | Entwurf einer nicht übertragbaren Währung für das eigene Wort, mit ausgeloster Jury ([Beschreibung](src/currency/README.md)) | Getestet, nicht veröffentlicht. Der Baustein für Zufall fehlt noch |
| `src/identity/` | Entwurf für das Datenschutzmodell von Version 2: ein Mensch, mehrere Rollen, die sich nicht verknüpfen lassen ([Beschreibung](src/identity/README.md)) | Getestet, nicht veröffentlicht. Self ist in den Tests eine Attrappe |

## Testen

Du brauchst [Foundry](https://getfoundry.sh). Die Bibliotheken liegen fest im Ordner `lib/`: OpenZeppelin Contracts 5.7.0, forge-std 1.17.0 und für die anonymen Nachweise Semaphore 4.14.5 mit zwei Hilfsbibliotheken. Ein `git submodule update` ist nicht nötig.

```bash
cd satya-agent/contracts
forge test
```

GitHub führt die Tests bei jeder Änderung und einmal pro Woche aus.

## Bekannte Schwächen von SatyaCelo (Version 1)

- **Datenschutz:** Jede Erklärung speichert den Self-Nullifier, die Wallet und die Agent-ID öffentlich. So lassen sich alle Erklärungen eines Menschen dauerhaft verknüpfen. Der Vertrag ist deshalb nicht für echte Identitäten gedacht.
- **`proveSelfContradiction` kann nie greifen:** Die Funktion sucht zwei gegensätzliche Erklärungen desselben Menschen zum selben Inhalt. Der Vertrag lässt aber nur eine Erklärung je Mensch und Inhalt zu und lehnt die zweite mit `AlreadyDeclared` ab, auch nach einem Widerruf. Kein Test zeigt einen erfolgreichen Aufruf.

Die beiden Entwürfe für Version 2 gehen das an: Namen lassen sich nicht mehr verknüpfen, und zwei Erklärungen eines Namens, die sich ausschließen, fallen ohne Jury. Widersprüche zwischen zwei Namen desselben Menschen bleiben unbemerkt. Der Vertrag im Testnetz lässt sich nicht ändern, weil er keinen Admin und keinen Upgrade-Weg hat.

## SatyaHumanSBT

Der Nachweis besagt nur, dass die Self-Prüfung für diese Person gerade gültig ist. Er sagt nicht, dass ein Inhalt von einem Menschen stammt, und er erkennt keine KI.

- **Ausgeben:** `claim(agentId)` klappt nur für den Eigentümer einer Self Agent ID mit gültigem, frischem Menschen-Nachweis.
- **Einmalig:** Pro Self-Nullifier gibt es einen Nachweis. Weitere Agent-IDs derselben Person erneuern ihn, statt einen zweiten zu erzeugen.
- **Nicht übertragbar:** Übertragungen und Freigaben sind gesperrt, `locked(tokenId)` ist immer `true`.
- **Gültigkeit:** `isHuman(wallet)` ist nur `true`, solange der Nachweis frisch ist und die Wallet die verknüpfte Agent-ID noch besitzt.
- **Neue Wallet:** Mit `recover(agentId)` zieht dieselbe Person ihren Nachweis um. Der alte Token wird dabei gelöscht.
- **Zurückgeben:** `renounce()` löscht den eigenen Token.

Es gibt keinen Admin und keinen Upgrade-Weg. Auch hier sind Wallet und Agent-ID öffentlich, und der Nullifier lässt sich aus dem Speicher des Vertrags lesen. Satya verlässt sich bei Einmaligkeit und Gültigkeit auf den Registry-Vertrag von Self.

## Veröffentlichen

- `script/DeploySatyaHumanSBT.s.sol` läuft nur auf Celo Sepolia und bricht auf jedem anderen Netz ab. Es wurde noch nicht ausgeführt.
- `script/DeployCelo.s.sol` ist das Skript für `SatyaCelo`. Es kennt neben Celo Sepolia auch das Mainnet. Führe es dort nicht aus.

Ein Mainnet-Deployment ist nicht vorgesehen, solange Version 2, eine unabhängige Prüfung und eine Datenschutz-Folgenabschätzung fehlen.
