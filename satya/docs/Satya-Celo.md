# Satya auf Celo

**Herkunft von Inhalten als öffentliches Register: jede Erklärung an genau einen Menschen gebunden.**

*satya* (सत्य) ist Sanskrit für Wahrheit. Gemeint ist nicht eine Behauptung, sondern etwas, für das jemand einsteht.

Dieses Dokument beschreibt die Technik von Version 1. Es stammt vom Oktober 2026 und wurde am 22. Dezember 2026 berichtigt. Den aktuellen Stand und die Grenzen nennt das [README im Hauptordner](../../README.md#deutsch).

| | |
|---|---|
| Vertrag | [`0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001`](https://celo-sepolia.blockscout.com/address/0x58d5f2c2ac866D7828b7e2Bf1A3542C3536c3001) (Quellcode verifiziert) |
| Netz | Celo Sepolia (11142220), ein Testnetz |
| Bezahlter Endpunkt | `POST /api/x402/verify` · 0,01 Test-USDC je Anfrage, nicht dauerhaft in Betrieb |
| Agentenprofil | `/.well-known/agent.json`, ERC-8004 agentId **453** |
| Tests | Laufen auf GitHub bei jeder Änderung, siehe Abzeichen im README |

---

## 1. Das Problem, ehrlich benannt

Die Frage „Hat eine KI das geschrieben?" lässt sich **nicht zuverlässig am Inhalt selbst beantworten**. Das ist kein Werkzeugmangel, sondern ein bewiesenes Ergebnis: Sadasivan et al. zeigen, dass die Erkennbarkeit mit besseren Modellen gegen den Zufall konvergiert; Zhang et al. zeigen, dass starke Wasserzeichen unter realistischen Annahmen nicht existieren können. Jeder Detektor, der ein Urteil aus Stil oder Statistik ableitet, produziert Fehlalarme – und trifft dabei systematisch Nicht-Muttersprachler.

Gleichzeitig gilt seit dem 2. August 2026 Artikel 50 der KI-Verordnung: KI-Anbieter müssen ihre Ausgaben maschinenlesbar kennzeichnen. Für Systeme, die vorher auf dem Markt waren, gilt das seit dem 2. Dezember 2026 ([EU-Kommission](https://digital-strategy.ec.europa.eu/en/faqs/transparency-obligations-under-article-50-ai-act)). Es entsteht also eine Welt, in der **Herkunft erklärt wird**, statt erraten zu werden.

Satya zieht daraus die Konsequenz:

> Nicht raten, wer etwas geschrieben hat, sondern festhalten, **wer sich dafür verbürgt**.

## 2. Was auf Celo neu ist

Die bestehende Prüfschicht (C2PA gegen die offizielle Trust List, Metadaten, Wasserzeichen, Siegel) beantwortet: *Was behauptet die Datei über sich selbst?* Sie beantwortet **nicht**: *Wer haftet dafür, und ist das derselbe, der gestern das Gegenteil sagte?*

Der Vertrag auf Celo beantwortet einen Teil davon. Er hat drei Eigenschaften:

### a) Eine Person, eine Stimme – nicht eine Wallet, eine Stimme

Jede Erklärung wird über **Self Agent ID** an den ZK-Nullifier eines Ausweises gebunden. Wallets sind beliebig vermehrbar, Ausweise nicht. Im Testnetz nimmt Self nur [Test-Ausweise](https://docs.self.xyz/docs/agent-id/overview/) an.

So sah das im Oktober 2026 im Testnetz aus:

| Self agentId | Wallet | Nullifier |
|---|---|---|
| 1 | Wallet A | Nullifier X |
| 2 | Wallet B | derselbe |
| 3 | Wallet B | derselbe |

Drei Agenten, zwei Wallets, **ein Ausweis**. In einem einfachen Register hätte diese Person drei Stimmen. Satya zählt eine: `declareAsHuman` lehnt die zweite Erklärung desselben Nullifiers zum selben Inhalt ab.

### b) Kein Betreiber, der Einträge ändern kann

**Der Vertrag hat keinen Eigentümer.** Nach dem Deployment gibt es keine privilegierte Rolle mehr. Wer eine Erklärung abgibt, kann sie zurückziehen, aber nicht löschen und nicht ersetzen.

**Berichtigung vom 22. Dezember 2026:** Hier stand, jeder könne Lügen mit `proveSelfContradiction` widerlegen. Das stimmt für Version 1 nicht. Die Funktion braucht zwei gegensätzliche Erklärungen desselben Menschen zum selben Inhalt. Der Vertrag lässt aber nur eine zu und lehnt die zweite ab. Die Funktion kann deshalb nie greifen. Version 2 muss das lösen.

### c) Bezahlen ohne Konto

Ein Agent, der wissen will, ob er einer Datei trauen kann, braucht keinen Account und keinen API-Schlüssel:

```
POST /api/x402/verify          → 402, Preis: 0,01 USDC auf celo-sepolia
POST /api/x402/verify          → 200 + Befund + Quittung
  X-PAYMENT: <signierte EIP-3009-Autorisierung>
```

Ein Durchlauf im Testnetz vom Oktober 2026, bezahlt mit Test-USDC ohne Geldwert:

```
402 Payment Required — 0.01 USDC on celo-sepolia
Guthaben vorher: 19.980000 USDC
→ 200 OK
   verdict  KI_NACHGEWIESEN (sicher)
   proof    C2PA: Signiertes Manifest von OpenAI OpCo, LLC …
   register AI_GENERATED via AGENT_8004
   Zahlung  settled=True
            0xc3f8a7eebc67969f51e6c8b43e329b8e91fa3e118413fc8b4ea76d8b65c8e16b
Guthaben nachher: 19.970000 USDC
```

## 3. Architektur

![Architektur](architektur-celo.png)

Der Vertrag spricht mit zwei bestehenden Celo-Registern und besitzt selbst nichts:

| Rolle | Vertrag auf Celo Sepolia |
|---|---|
| Menschlichkeit + Agentenbindung | Self Agent ID `0x043DaCac8b0771DD5b444bCC88f2f8BBDBEdd379` |
| Agentenidentität | ERC-8004 `0x8004A818BFB912233c491871b3d84c89A494BD9e` |
| Bezahlung | x402-Facilitator `api.x402.sepolia.celo.org`, USDC `0x01C5C012…BC44E` |

### Drei Wege, sich zu erklären

| Funktion | Wer | Was der Vertrag prüft |
|---|---|---|
| `declareAsHuman` | verifizierter Mensch | Self-Nachweis vorhanden **und** frisch; Nullifier hat zu diesem Inhalt noch nichts erklärt |
| `declareAsAgent` | Agent eines verifizierten Menschen | Agent gehört dem Aufrufer; Mensch dahinter wird mitgeführt; darf **nie** „nur Mensch" behaupten |
| `declareAsAgent8004` | reiner ERC-8004-Agent | Wallet stimmt mit der Registry überein; ohne Mensch dahinter, daher nur „von KI erzeugt“ möglich |

Dazu `anchorSeal`: eine EIP-712-signierte Erklärung, die **ein Dritter** einreichen und bezahlen kann. Der Mensch signiert offline, der Dienst trägt die Gaskosten – wichtig, weil sonst jeder Zeuge erst CELO besorgen müsste.

### Kosten

| Aufruf | Gas | Auf Celo real |
|---|---|---|
| `declareAsHuman` | ~153 000 | Bruchteile eines Cents |
| `declareAsAgent8004` | 129 331 ([Tx](https://celo-sepolia.blockscout.com/tx/0x77cc7734337f34d7bb6d9739f6e09c6e5164e6fa4f887442d0d96030fedddfa8)) | gemessen |
| Vertragsgröße | 10 016 Byte | weit unter dem Limit |

## 4. Was bewiesen ist – und was nicht

Satya unterscheidet strikt zwischen **Beweis** und **Indiz**, und sagt „weiß ich nicht", wenn es nichts weiß.

| Stufe | Beispiel | Darf entscheiden? |
|---|---|---|
| **Beweis** | C2PA-Signatur, über die offizielle Trust List verifiziert; Erklärung eines verifizierten Menschen | ja |
| **Indiz** | unsignierte Metadaten, offene Wasserzeichen, Textähnlichkeit | nein, wird nur angezeigt |
| **Unbestimmt** | nichts davon vorhanden | ehrliche Antwort |

Gemessen an einem Testkorpus von 22 Fällen mit bekannter Wahrheit:

| | Satya | naiver Indizien-Detektor |
|---|---|---|
| trifft überhaupt eine Aussage | 9 von 22 (41 %) | 16 von 22 |
| davon falsch | **1** | **5** |
| davon unschuldige als KI beschuldigt | 0 | 3 |

Der naive Detektor antwortet öfter und liegt dabei fünfmal daneben. Dreimal trifft es ein echtes Foto, etwa das „echte Foto mit nachträglich eingefügten Stable-Diffusion-Parametern". Satya schweigt in diesen Fällen. Der Korpus ist klein und selbst gebaut, er sagt nichts über die allgemeine Genauigkeit.

**Der eine Fehler ist der interessante.** Fall 22: Mallory ist ein verifizierter Mensch und versiegelt einen KI-Text wahrheitswidrig als „ohne KI". Nichts an der Datei verrät das. Satya urteilt sicher und falsch – eine konsistente Lüge einer haftbaren Person ist durch Prüfung des Inhalts nicht aufzudecken.

In einem zweiten Lauf sinkt dieser Fehler auf null. Dort hat der Betreiber des **lokalen Demo-Registers** Mallory gesperrt. Mit dem Vertrag auf Celo hat das nichts zu tun: Er hat keinen Betreiber und keine Sperre. Was nach einer falschen Erklärung passieren soll, ist für Version 2 noch offen.

**Grenzen, offen gesagt:**

- Wer eine Datei ohne jeden Nachweis hochlädt, bekommt „unbestimmt". Das ist das Richtige, aber keine Antwort auf die Frage, die viele stellen.
- Ein verifizierter Mensch, der lügt, bleibt unentdeckt. Satya hält nur fest, wer die Erklärung abgegeben hat.
- Die Abdeckung von 41 % ist niedrig. Das ist der Preis dafür, nie zu raten – und sie steigt genau in dem Maß, wie Artikel 50 die Kennzeichnung zur Pflicht macht.
- Self Agent ID ist eine Vertrauensannahme. Fällt sie, fällt die Personenbindung.
- Celo Sepolia ist ein Testnetz. Die Self-Nachweise dort stammen aus Test-Ausweisen.
- Jede Erklärung veröffentlicht den Nullifier, die Wallet und die Agent-ID. So lassen sich alle Erklärungen eines Menschen verknüpfen, und löschen lässt sich nichts. Version 1 ist deshalb nicht für echte Identitäten geeignet.
- Der Prüfdienst zeigt die Einträge aus dem Celo-Register nur neben seinem Urteil an. Sie ändern das Urteil nicht.
- Die x402-Abrechnung läuft derzeit über den direkten EIP-3009-Pfad, weil der Settlement-Endpunkt des Celo-Facilitators einen Dashboard-Schlüssel verlangt, der eine Wallet-Signatur im Browser erfordert. Der Verifikationspfad läuft über den Facilitator.

## 5. Selbst ausprobieren

```bash
git clone https://github.com/manuelpicard/Satya-Celo.git
cd Satya-Celo/satya
pip install -r requirements.txt

# Dienst lokal starten, verbunden mit dem Celo-Register im Testnetz
X402_PAY_TO=<deine Wallet-Adresse> bash demo/serve.sh 8000

# Register abfragen, in einem zweiten Terminal
curl -s http://localhost:8000/api/celo/herkunft/0xd7c2d77c62016c1038466eb73df60ae1a01ba8ba2755510bdcbedbeb1dab2364
```

Die Skripte `demo/celo_flow.py` und `demo/x402_client.py` zeigen den ganzen Ablauf mit eigenen Test-Wallets. Sie senden Transaktionen im Testnetz.

Vertragstests:

```bash
cd contracts && forge test
```

## 6. Warum Celo

1. **Self Agent ID** läuft auf Celo und bindet Agenten an einen per Ausweis geprüften Menschen.
2. **Geringe Kosten.** Ein Register für Erklärungen funktioniert nur, wenn eine Erklärung sehr wenig kostet.
3. **x402 mit USDC**, damit ein Agent einen Dienst ohne Konto bezahlen kann.

---

### Quellen

- Sadasivan et al., *Can AI-Generated Text be Reliably Detected?* (arXiv 2303.11156)
- Zhang et al., *Watermarks in the Sand* (arXiv 2311.04378)
- Verordnung (EU) 2024/1689 (KI-Verordnung), Artikel 50
- C2PA-Spezifikation 2.2 und offizielle Trust List (c2pa.org)
- Celo-Dokumentation: Self Agent ID, ERC-8004, x402
