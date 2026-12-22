// Generates ../ProofFixtures.sol: real Semaphore proofs for SatyaIdentityProofs.t.sol.
//
// Run it only when a scope, a message or the cast of the test changes. The contract tests
// themselves need neither Node nor this script.
//
//   mkdir /tmp/satya-zk && cd /tmp/satya-zk && npm init -y
//   npm install @semaphore-protocol/{identity,group,proof}@4.14.5 @zk-kit/semaphore-artifacts@4.13.0
//   node <repo>/satya-agent/contracts/test/identity/fixtures/generate.mjs /tmp/satya-zk
//
// The secrets below are public test values.
import { createRequire } from 'node:module'
import { writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { join } from 'node:path'

const [workdir, artifacts = join(process.argv[2], 'node_modules/@zk-kit/semaphore-artifacts')] = process.argv.slice(2)
const require = createRequire(join(workdir, 'package.json'))
const { Identity } = require('@semaphore-protocol/identity')
const { Group } = require('@semaphore-protocol/group')
const { generateProof } = require('@semaphore-protocol/proof')
const { AbiCoder, Wallet, id, keccak256, toBeHex } = require('ethers')

const CHAIN = 31337n
const CONTRACT = '0x5a7A000000000000000000000000000000002027'
const DEPTH = 20
const wasm = join(artifacts, `semaphore-${DEPTH}.wasm`)
const zkey = join(artifacts, `semaphore-${DEPTH}.zkey`)

const abi = AbiCoder.defaultAbiCoder()
const digest = (types, values) => BigInt(keccak256(abi.encode(types, values)))
const scopeOf = (purpose, period, index) =>
  digest(['uint256', 'address', 'string', 'uint256', 'uint256'], [CHAIN, CONTRACT.toLowerCase(), purpose, period, index])
const keyOf = (label) => new Wallet(id(label)).address
const identity = (label) => new Identity(`satya test ${label}`)
const nameId = (nullifier) => keccak256(abi.encode(['string', 'uint256'], ['satya name', nullifier]))

const people = Array.from({ length: 17 }, (_, i) => i)
const year2027 = people.map((i) => identity(`2027 person ${i}`))
const firstRights = people.map((i) => identity(`once person ${i}`))
const year2028 = people.slice(12).map((i) => identity(`2028 person ${i}`))
const jurors = [16, 3, 7].map((i) => identity(`service 2027 Q2 person ${i}`))

const crowd2027 = new Group(year2027.map((p) => p.commitment))
const crowdFirst = new Group(firstRights.map((p) => p.commitment))
const crowd2028 = new Group(year2028.map((p) => p.commitment))
const crowdJurors = new Group(jurors.map((p) => p.commitment))

const prove = async (who, crowd, message, scope) => generateProof(who, crowd, message, scope, DEPTH, { wasm, zkey })
// The nullifier depends only on secret and scope, so it is known before the real proof exists.
const nullifierOf = async (who, crowd, scope) => BigInt((await prove(who, crowd, 0n, scope)).nullifier)

const [ALICE, Q2] = [16, 2027 * 4 + 1]
const proofs = {}

{
  const place = await nullifierOf(year2027[ALICE], crowd2027, scopeOf('name', 2027, 0))
  const first = await nullifierOf(firstRights[ALICE], crowdFirst, scopeOf('first', 0, 0))
  const message = digest(['string', 'address', 'uint256', 'uint256'], ['create name', keyOf('alice name'), place, first])
  proofs.createPlace = await prove(year2027[ALICE], crowd2027, message, scopeOf('name', 2027, 0))
  proofs.createFirst = await prove(firstRights[ALICE], crowdFirst, message, scopeOf('first', 0, 0))

  const name = nameId(place)
  proofs.changeKey = await prove(
    year2027[ALICE], crowd2027,
    digest(['string', 'bytes32', 'address', 'uint256'], ['change key', name, keyOf('alice name, new key'), 0]),
    scopeOf('name', 2027, 0)
  )
  proofs.renew = await prove(
    year2028[4], crowd2028, digest(['string', 'bytes32'], ['renew name', name]), scopeOf('name', 2028, 1)
  )
  proofs.claimService = await prove(
    jurors[0], crowdJurors, digest(['string', 'bytes32'], ['claim service', name]), scopeOf('service', Q2, 0)
  )
}
{
  const place = await nullifierOf(year2027[ALICE], crowd2027, scopeOf('name', 2027, 1))
  const message = digest(['string', 'address', 'uint256', 'uint256'], ['create name', keyOf('alice restart'), place, 0])
  proofs.restart = await prove(year2027[ALICE], crowd2027, message, scopeOf('name', 2027, 1))
}
for (const [i, person] of [16, 3, 7].entries()) {
  const message = digest(['string', 'address', 'uint256'], ['take seat', keyOf(`seat ${i}`), jurors[i].commitment])
  proofs[`seat${i}`] = await prove(year2027[person], crowd2027, message, scopeOf('seat', Q2, 0))
}

const list = (name, group) =>
  `    function ${name}() internal pure returns (uint256[] memory c) {\n        c = new uint256[](${group.length});\n` +
  group.map((p, i) => `        c[${i}] = ${p.commitment};`).join('\n') + '\n    }\n'
const struct = (name, p) =>
  `    function ${name}() internal pure returns (ISemaphore.SemaphoreProof memory) {\n` +
  `        return ISemaphore.SemaphoreProof({\n            merkleTreeDepth: ${p.merkleTreeDepth},\n` +
  `            merkleTreeRoot: ${p.merkleTreeRoot},\n            nullifier: ${p.nullifier},\n` +
  `            message: ${toBeHex(BigInt(p.message), 32)},\n            scope: ${toBeHex(BigInt(p.scope), 32)},\n` +
  `            points: [\n${p.points.map((x, i) => `                ${i ? '' : 'uint256('}${toBeHex(BigInt(x), 32)}${i ? '' : ')'}`).join(',\n')}\n            ]\n        });\n    }\n`

writeFileSync(
  fileURLToPath(new URL('../ProofFixtures.sol', import.meta.url)),
  `// SPDX-License-Identifier: MIT\npragma solidity ^0.8.24;\n\n` +
  `import {ISemaphore} from "@semaphore-protocol/contracts/interfaces/ISemaphore.sol";\n\n` +
  `/// @dev Generated by fixtures/generate.mjs. Real Groth16 proofs, made with public test secrets.\n` +
  `library ProofFixtures {\n    address internal constant IDENTITY = ${CONTRACT};\n\n` +
  [list('year2027', year2027), list('firstRights', firstRights), list('year2028', year2028), list('jurors', jurors),
    ...Object.entries(proofs).map(([name, p]) => struct(name, p))].join('\n') + '}\n'
)
process.exit(0) // snarkjs keeps worker threads open
