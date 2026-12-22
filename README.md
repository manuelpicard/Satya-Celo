# Satya

[![CI](https://github.com/manuelpicard/Satya-Celo/actions/workflows/ci.yml/badge.svg)](https://github.com/manuelpicard/Satya-Celo/actions/workflows/ci.yml)

**Satya Seal: a verified person stands behind a piece of content, and anyone can check it.**

*satya* (सत्य) is Sanskrit for "truth". [Auf Deutsch](#deutsch)

> Satya shows **who** declares something, not that it is true.

## The idea

AI detectors guess, and sometimes they accuse the wrong person. Satya does not guess, and it does not claim to recognise AI. It asks a question that can be answered: does someone stand behind this content?

1. A person proves with [Self](https://docs.self.xyz/docs/agent-id/overview/) that they are a real, unique human. This uses the chip in a passport or ID card and a zero-knowledge proof. Satya never sees the passport data.
2. That person declares on the Celo blockchain: *"This content is mine, made without AI."*
3. Anyone can look up the declaration. It carries a pseudonym, not a name.

If there is no such proof, the answer is "undetermined". Satya is meant for people who create and publish: writers, artists and editorial teams.

## Status

**Prototype, December 2026. Test network only, not audited, not ready for real use.**

| Part | State |
|---|---|
| Registry contract `SatyaCelo`, version 1 | Runs on the **Celo Sepolia test network** at [`0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001`](https://celo-sepolia.blockscout.com/address/0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001), source code verified. Not on mainnet. |
| Web app (`satya-agent/`) | Runs locally. It looks up declarations and can send your own from your wallet. There is no public website. |
| Checking service (`satya/`) | Runs locally. It checks C2PA signatures and seals and gives a verdict. |
| Credential `SatyaHumanSBT` for verified people | Written and tested, not deployed. An optional building block. |
| Paid checks for software agents (x402) | Prototype on the test network. |
| Satya Seal version 2 | Planned, see [Open points](#open-points). |
| Privacy model for version 2 | [Draft](satya-agent/contracts/src/identity/README.md), not deployed, not audited. |
| A Satya token | There is none today. If someone offers you one, it is not from this project. |
| A currency for a person's word | [Draft](satya-agent/contracts/src/currency/README.md), not deployed, not audited. By design it cannot be bought, sold or sent. |

## Limits

- **A proof is not the truth.** A verified person can lie. In our own test set of 22 cases, "Mallory" declares an AI text as made without AI, and Satya gives a verdict that is certain but wrong. That was 1 of 9 certain verdicts. The set is small and our own, so it does not show how accurate Satya is in general.
- **No proof means nothing.** A missing entry is neither a sign of AI nor a sign of human work.
- **A lie has no consequences yet.** Version 1 accepts one declaration per person and content. It can be withdrawn, but not replaced. The function `proveSelfContradiction` was meant to expose people who contradict themselves. It can never succeed in version 1, because the contract already rejects the second declaration.
- **"Unique" is only as good as Self.** Self derives its identifier [per passport](https://reports.zksecurity.xyz/reports/celo-self-audit/), so a person with two passports may count twice.
- **The checking service does not use the Celo registry for its verdict yet.** It only shows the entries next to the verdict. The verdict "a person vouches for it" still depends on an older demo registry on a local chain.

## Privacy

Version 1 must not be used with real identities. For every declaration it writes the Self pseudonym (nullifier), the wallet and the agent ID to a public blockchain. All declarations of one person can be linked to each other and to every agent this person has registered with Self Agent ID. Nothing on a blockchain can be deleted.

On Celo Sepolia, Self [accepts only test passports](https://docs.self.xyz/docs/agent-id/overview/). So the registry holds no real identities today.

The [draft for version 2](satya-agent/contracts/src/identity/README.md) uses Self only at the door, with an identifier that exists only inside Satya and changes every year. After that a person acts under names that nothing on the chain connects, as long as the app leaves time between the steps and someone else pays the fees. One trade-off remains: everything declared under one name can be linked, otherwise nobody could be held to it. And two names of one person can contradict each other without anyone noticing.

## How a verdict works

A verdict counts as certain only if a cryptographic proof from an identifiable party was checked. Certain means it is certain **who** declared something. Metadata, open watermarks and similarity are only hints. They are shown, but they never decide. The code uses German names.

| Verdict | Meaning | Certain | Based on |
|---|---|---|---|
| `KI_NACHGEWIESEN` | AI was involved | yes | C2PA signature of an AI provider on the official trust list, entry by a registered AI provider, or an honest "made with AI" seal |
| `MENSCH_BEZEUGT` | A person vouches for it | yes | Seal or registry entry of a verified person (older demo registry, see [Limits](#limits)) |
| `KAMERA_NACHGEWIESEN` | Signed by a camera | yes | C2PA signature of a trusted capture device |
| `WIDERSPRUCH` | Contradiction | no | Valid proofs contradict each other |
| `HERKUNFT_GEBROCHEN` | Changed after signing | no | The content no longer matches its signature |
| `UNBESTIMMT` | Undetermined | no | No proof that can be checked |

The rule is a small function without side effects: [`satya/satya/verdict.py`](satya/satya/verdict.py).

## Try it

Every block starts in the main folder of this repository.

```bash
# Check a file or a text on your own computer (Python 3.12 or newer, output in German)
cd satya
pip install -r requirements.txt
python -m satya pruefen demo/corpus/01_bild_ki_openai_original.png
python -m satya pruefen --text "Any text"

# The same as a web page on http://localhost:8000
uvicorn satya.server:app --port 8000
```

```bash
# Web app on http://localhost:3000 (Node.js 20 or newer)
cd satya-agent
npm ci
npm run build
npm run start
```

```bash
# Contract tests, needs Foundry (https://getfoundry.sh)
cd satya-agent/contracts
forge test
```

GitHub runs the Python tests, the contract tests and the app build on every push and once a week. The badge at the top shows the latest result.

The demo keys in this repository are the public test accounts of the Anvil tool. Never use them for real funds.

## Folders

| Folder | Content |
|---|---|
| [`satya/`](satya/README.md) | Checking service in Python: C2PA, seals, verdict, x402, test set |
| [`satya-agent/`](satya-agent/README.md) | Web app (Next.js) |
| [`satya-agent/contracts/`](satya-agent/contracts/README.md) | Solidity contracts with tests (Foundry) |
| [`satya/docs/`](satya/docs) | Background: concept, Celo details, research (German) |

## Open points

Before anyone uses Satya for real, this has to be done:

1. Build version 2 with better privacy: an identifier that exists only inside Satya, and nothing personal on the blockchain.
2. Decide what happens after a false declaration.
3. Connect the checking service to the Celo registry.
4. Have the contracts audited independently and complete a data protection impact assessment (GDPR).

Until then there is no mainnet deployment and no real payment.

## License

Code and documentation: [MIT](LICENSE). Two test photos, the C2PA trust lists and the bundled Solidity libraries belong to others and keep their own licenses, see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

## Deutsch

**Satya Seal: Ein verifizierter Mensch steht für einen Inhalt ein, und jeder kann das prüfen.**

> Satya belegt, **wer** etwas erklärt, nicht, dass es wahr ist.

**Die Idee.** KI-Detektoren raten und beschuldigen dabei manchmal die Falschen. Satya rät nicht und behauptet nicht, KI zu erkennen. Ein Mensch weist mit [Self](https://docs.self.xyz/docs/agent-id/overview/) nach, dass er ein echter, einmaliger Mensch ist. Das läuft über den Chip im Ausweis und einen Zero-Knowledge-Nachweis. Satya sieht die Ausweisdaten nie. Danach erklärt dieser Mensch auf der Celo-Blockchain: „Dieser Inhalt ist von mir, ohne KI.“ Jeder kann die Erklärung nachschlagen. Sie trägt ein Pseudonym, keinen Namen. Fehlt so ein Nachweis, lautet die Antwort „unbestimmt“. Gedacht ist Satya für Kreative, Autoren und Redaktionen.

**Der Stand.** Das hier ist ein Prototyp vom Dezember 2026. Er läuft nur im Testnetz Celo Sepolia, ist nicht unabhängig geprüft und nicht für den echten Einsatz bereit. Es gibt keine öffentliche Website und kein Mainnet. Einen Satya-Token gibt es heute nicht. Wer dir einen anbietet, gehört nicht zu diesem Projekt. Im Code liegt nur ein [Entwurf für eine Währung](satya-agent/contracts/src/currency/README.md), die man weder kaufen noch verkaufen noch verschicken kann. Er läuft nirgends und ist nicht unabhängig geprüft.

**Die Grenzen.**

- Ein Nachweis ist nicht die Wahrheit. Auch ein verifizierter Mensch kann lügen. In unserem Testkorpus mit 22 Fällen war deshalb eines von 9 sicheren Urteilen falsch.
- Fehlt ein Nachweis, sagt das nichts aus, weder für noch gegen KI.
- Eine Lüge hat bisher keine Folgen. Die Funktion `proveSelfContradiction` sollte Menschen überführen, die sich selbst widersprechen. In Version 1 kann sie nie greifen, weil der Vertrag die zweite Erklärung schon vorher ablehnt.
- Der Prüfdienst nutzt das Celo-Register noch nicht für sein Urteil. Er zeigt die Einträge nur daneben an.

**Der Datenschutz.** Version 1 ist nicht für echte Identitäten geeignet. Sie schreibt zu jeder Erklärung das Self-Pseudonym, die Wallet und die Agent-ID öffentlich auf die Blockchain. Damit lassen sich alle Erklärungen eines Menschen verknüpfen, und löschen lässt sich dort nichts. Im Testnetz nimmt Self nur Test-Ausweise an, echte Identitäten stehen also nicht im Register. Der [Entwurf für Version 2](satya-agent/contracts/src/identity/README.md) benutzt Self nur am Einlass, mit einer Kennung, die es nur innerhalb von Satya gibt und die jedes Jahr wechselt. Danach handelt ein Mensch unter Namen, die auf der Blockchain nichts miteinander verbindet, solange die App Zeit zwischen den Schritten lässt und jemand anderes die Gebühren zahlt. Eine Abwägung bleibt: Alles, was unter einem Namen erklärt wird, lässt sich verknüpfen, sonst müsste niemand dafür einstehen. Und zwei Namen desselben Menschen können sich widersprechen, ohne dass es jemand merkt.

**Mehr dazu.** Ausprobieren: siehe [Try it](#try-it). Einzelheiten zum Prüfdienst: [`satya/README.md`](satya/README.md). Zur Web-App: [`satya-agent/README.md`](satya-agent/README.md).

**Die Lizenz.** Code und Dokumentation stehen unter der [MIT-Lizenz](LICENSE). Fremdes Material steht in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
