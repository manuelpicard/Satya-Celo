# Satya, a currency for a person's word (prototype)

**Status: design prototype. Not audited, not deployed anywhere, not used by the app.** The [identity contract](../identity/README.md) it needs is a prototype too, the randomness adapter does not exist yet. The tests here use mocks for both. `test/identity/SatyaTogether.t.sol` runs currency, jury and identity together.

Satya cannot be bought, sold or sent. Every account belongs to a verified human and holds at most 100 Satya, which is one full word. Whoever makes a statement puts a part of that word behind it. If the statement is refuted, the stake is gone and nobody receives it. Only time creates Satya.

The contract does not know what is true. It records who stands behind a statement, with how much, and what randomly drawn people made of the evidence.

## Rules

| | |
|---|---|
| Start | 20 Satya. Coming back under a new name starts at -100 |
| Growth | 2 per week up to 50, up to 100 after a season of jury service, back to 50 without it |
| Stake | 1 to 100 Satya, bound for 30 days. On-chain there is only a salted commitment |
| Lot | After the first day, a statement is reviewed with a chance of stake / 500, even if nobody objects |
| Objection | Open to every account for three years. Stake 10, then 20, then 40 |
| Cost of an objection | Right: nothing. Unsettled or dropped: half. Unfounded: all. There is never a reward |
| First look | After a lot, 5 jurors look first. 3 of them can clear the statement. They cannot refute it |
| Jury | 15 jurors, 10 votes needed. A missing vote counts for neither side |
| Refuted | 1st time: the stake. 2nd within three years: everything. 3rd: -100, about a year of silence |
| Conceded | Half of that. Silence after a lot counts as conceded, silence after an objection does not |
| Contradiction | Two statements of one name that exclude each other fall without a jury |

There is no owner, no pause, no upgrade and no minting. Jurors are unpaid, and a jury seat has no balance, so Satya never count as votes.

## Files

- [`Satya.sol`](Satya.sol): accounts, statements, objections, penalties
- [`SatyaJury.sol`](SatyaJury.sol): draw, sealed votes, verdicts, record of service
- [`ISatyaIdentity.sol`](../interfaces/ISatyaIdentity.sol): what an identity adapter has to promise
- [`IRandomBeacon.sol`](../interfaces/IRandomBeacon.sol): what a randomness adapter has to promise
- [`satya_currency.py`](../../simulations/satya_currency.py): the numbers behind the parameters

```sh
forge test --match-path 'test/currency/*'
python simulations/satya_currency.py   # needs numpy
```

## Known limits

- The numbers assume that jurors find 60 % of the lies they review. Nobody has measured that.
- "Made without AI" often cannot be settled. The verdict is then "undecided". An AI detector alone should never be enough to refute a statement.
- Providers such as Self verify documents, not people. A new passport is a fresh start.
- With fewer than 100 jurors in a season nothing is reviewed: no lot picks a statement, and objections are refused.
- With few jurors a jury is cheap to buy. With 100 honest seats, about 160 bought identities decide half of all verdicts.
- The lot does not draw itself. Someone has to call `drawLot` within 30 days, or the statement goes unreviewed. Anyone may do it.
- All statements of one name can be linked to each other. That is the price of accountability.
- The contract forgets strikes after three years. The chain does not.
- Whoever withdraws in time goes unpunished: a withdrawn statement stays visible but cannot be challenged.
- There is no appeal against a verdict.
- Fees have to be paid by a third party (a paymaster). Otherwise the origin of the money shows which name and which jury seat belong to one person.
