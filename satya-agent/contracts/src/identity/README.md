# Satya identity, the privacy model of V2 (prototype)

**Status: design prototype. Not audited, not deployed anywhere, not used by the app.** Self is a mock in the tests. The zero-knowledge proofs are real.

V1 writes one number per person on-chain, taken from a registry that all apps share. Everything a person declares can be read as one list, across apps. V2 replaces it: one verified person holds several public roles, and nobody can see on-chain that they belong together.

```text
Self, once per calendar year   ->  a place in the crowd of that year
Self, once in a lifetime       ->  a place in the crowd of first rights

place in the crowd of the year ->  up to 2 names, and 1 juror seat per quarter
first right                    ->  a name that is not marked as a restart (2 per passport, ever)
clean juror of a quarter       ->  1 service bonus for any one name
```

The arrows of the second block are [Semaphore](https://docs.semaphore.pse.dev/) proofs: "I am one of this crowd, and I have not used this right before."

## Rules

| | |
|---|---|
| Name | At most 2 valid names per person. Valid until 31 December, confirmed again every year. The coming year opens on 1 October |
| Restart | Only two names per passport ever start clean. Every later one is marked, and the currency starts it at -100 |
| Lost key | The yearly place replaces the key of a name. If the secret of that place is lost instead, the key can still take the name along to next year's place |
| Seat | One per person and quarter, taken in the quarter before. The list is complete before the quarter begins |
| Service | A seat without a missed call may boost one name, without saying which seat it was. From day 30 after the quarter |
| Keys | One address, one role, once. The contract refuses to reuse an address, so nobody links their own roles by accident |
| Crowd | No proof is accepted from a crowd smaller than `minCrowd` |

There is no owner, no upgrade and no way to look behind a name.

## Two traps this contract closes

- **Tree depth.** Semaphore's client publishes a shorter tree depth for the newest members of a crowd by default. In a crowd of 17 that identifies the 17th. The contract accepts one depth for everyone.
- **Too much shown.** If a client asks Self for a name, a nationality or a wallet address, the admission fails.

## Known limits

- **Self's yearly number is public.** It leads to no name and to no other year. It does show that some passport was admitted.
- **Timing.** Whoever creates a name minutes after being admitted can be matched. Clients should wait a random number of days, and never do two things for one person in a row.
- **Money.** Someone else has to pay the fees (a paymaster). All functions therefore accept a signature instead of a transaction from the key.
- **Self is trusted.** Every Self proof is made in Self's server enclave, which sees the person's secret. If the enclave is broken, the admissions can be matched to passports, but not the names.
- **A passport is not a person.** A second passport, or a new one with a new app, is a second identity. Names and places can be sold.
- **Contradictions are only provable within one name.** Two names of one person can contradict each other unnoticed.
- **Self calls this way of integrating "legacy".** Only `verifySelfProof` and `onVerificationSuccess` depend on it.

## Files

- [`SatyaIdentity.sol`](SatyaIdentity.sol): the contract, implements [`ISatyaIdentity`](../interfaces/ISatyaIdentity.sol)
- `test/identity/SatyaIdentityProofs.t.sol`: a year of one person with real proofs
- `test/identity/SatyaIdentity.t.sol`: the rules, and a random test of "never more than two names"
- `test/identity/SatyaTogether.t.sol`: identity, [currency and jury](../currency/README.md) together, one whole case with 120 people
- `test/identity/fixtures/generate.mjs`: makes the real proofs (only needed when a statement changes)

```sh
forge test --match-path 'test/identity/*'
```

Gas with real proofs in a crowd of 17, without Self's own share: admission 230,000 to 310,000, new name 620,000, restart 360,000, yearly confirmation 260,000, new key 280,000, seat 370,000, settling a seat 160,000, service bonus 250,000.
