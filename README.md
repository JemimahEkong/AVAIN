# AVAIN

**Cryptographic Capability and Migration Registry** on [X Layer](https://www.okx.com/xlayer), with migration policy enforced by an on-chain [TapeOut](https://tapeout.net) circuit.

Accounts and contracts publish the cryptographic schemes they support; applications look up capabilities, check account-to-contract compatibility, and drive controlled migrations between schemes. Every migration decision is evaluated on chain by a tape-out circuit before the registry is updated.

> **What a declaration proves.** Registering a scheme is a *declaration* by the subject. It does not prove that the account implements it, uses it securely, or controls the key. The only thing AVAIN verifies on chain is the policy decision itself, and the UI keeps those two words apart.

## Status

| Stage | State |
|---|---|
| Environment + TapeOut research + architecture | **done** — [BUILD_PLAN.md](./BUILD_PLAN.md) |
| Fork rehearsal (createCPU → mint → tapeout → eval) | **done** — §7.7 |
| Production contracts + tests | **done** — 120 tests (2 fork tests skip), §6.8 and §15 |
| Mainnet deployment tooling | **done** — `contracts/script/deploy-mainnet.sh`, rehearsed end to end on a chain-196 fork |
| Mainnet deploy + public frontend | **not started** — blocked on funding and a keystore (see below) |

**Nothing is deployed to mainnet yet.** The policy circuit exists only on local Anvil forks of X Layer, and the five contracts are built and tested but not broadcast. No backend exists and no key lives on a server.

### What still blocks the real deployment

1. A funded deployer EOA: **0.2 BEM** (0.11 required: 0.1 `createCPU` + 0.01 `mint`) and **~0.01 OKB** (gas, plus 0.0013 OKB per tape-out).
2. A Foundry keystore account: `cast wallet import avain-deployer --interactive`.

Then, from `contracts/`, with `.env.mainnet` filled in from `.env.mainnet.example`:

```bash
./script/deploy-mainnet.sh plan              # prints every step, sends nothing
./script/deploy-mainnet.sh deploy --broadcast # real deployment
./script/deploy-mainnet.sh verify            # read-only post-checks
```

`plan` is safe to run before funding. `deploy` without `--broadcast` is also a dry run. Full checklist: [BUILD_PLAN.md §15](./BUILD_PLAN.md).

What *is* proven: the 10-gate circuit taps out on the real TapeOut contracts, the production stack wired to it returns the expected decision for all 64 inputs, an allowed migration executes end to end (key version 1 → 2), and a denied downgrade cannot change registry state.

## Two facts that shaped the design

1. **TapeOut is not deployed on X Layer testnet (1952).** `eth_getCode` at the factory returns `0x` there and bytecode on mainnet (196). AVAIN targets mainnet and proves correctness on an anvil fork of mainnet instead of pretending a testnet integration exists.
2. **Every existing X Layer processor is fully minted** (`minted == supplyCap`), so AVAIN creates its own TapeOut processor to obtain the NAND transistors its policy circuit burns.

Both are documented with reproducible `cast` commands in [BUILD_PLAN.md §14](./BUILD_PLAN.md).

## Layout

```
contracts/
├── src/
│   ├── SchemeRegistry.sol        # scheme catalogue, strength levels 1–100
│   ├── CapabilityRegistry.sol    # declared capabilities, active scheme, key version
│   ├── MigrationManager.sol      # request / execute / cancel, pair policy
│   ├── TapeoutPolicyGate.sol     # the only TapeOut caller; pins the netlist digest
│   ├── ActivityLog.sol           # 256-entry on-chain ring buffer
│   ├── PolicySpec.sol            # the 70-byte netlist, shape, digest
│   ├── libraries/CompatibilityLib.sol
│   └── tapeout/ITapeout.sol      # verified minimal interfaces
├── test/                         # 7 suites, 120 tests (2 fork tests skip)
└── script/
    ├── deploy-mainnet.sh         # preflight | plan | deploy | verify (chain 196)
    ├── rehearse-fork.sh          # createCPU → mint → tapeout on a fork
    ├── Preflight.s.sol           # read-only mainnet checks
    ├── DeployAll.s.sol           # ActivityLog + registries + scheme catalogue
    ├── CreateProcessor.s.sol     # createCPU via the real TapeOut factory
    ├── DeployGateAndMM.s.sol     # gate (digest-pinned) + MigrationManager
    ├── WireContracts.s.sol       # writers, manager, pair policies
    ├── VerifyCircuit.s.sol       # 64-row truth table on the live circuit
    └── VerifyDeployment.s.sol    # full post-deploy read-only verification
frontend/                         # Next.js 14 dApp (chain 196 + local fork)
tools/policy-circuit.mjs          # netlist encoder, simulator, exhaustive self-check
BUILD_PLAN.md
```

## Quickstart

```bash
export PATH="$PATH:$HOME/.foundry/bin"   # Foundry 1.4.1 installed but not on PATH

# Policy circuit: encode the netlist and verify all 64 input combinations
node tools/policy-circuit.mjs

cd contracts
forge install OpenZeppelin/openzeppelin-contracts@v5.1.0   # if lib/ is empty
forge build
forge test            # 120 pass, 2 fork tests skip
```

### The full fork rehearsal (no real funds)

```bash
anvil --fork-url https://rpc.xlayer.tech --chain-id 196 --port 8545 --auto-impersonate &

RPC=http://127.0.0.1:8545 bash script/rehearse-fork.sh   # prints processor + circuit id

X_LAYER_RPC=http://127.0.0.1:8545 \
AVAIN_CIRCUITS=<printed> AVAIN_TRANSISTORS=<printed> AVAIN_CIRCUIT_ID=1 \
forge test --match-contract "ForkRehearsal|ForkMigration" -vv
```

The script funds itself by writing BEM slot 5 on the fork, so it never depends on a stranger's live balance.

## Stage 3 result

| Operation | Gas (local) | Gas (real circuit) |
|---|---|---|
| first `declare` | 257,728 | 257,728 |
| `requestMigration` | 295,051 | 313,210 |
| `executeMigration` | 145,024 | 202,373 |
| `eval` (10 gates) | — | 35,362 |

Deployment: ≈ 6.21 M gas total across five contracts (largest 2.07 M, runtime 9.2 KB). Circuit costs dominate, gas does not.

Request lifecycle: structural checks → six policy bits → TapeOut `eval` → stored `Pending` or `Denied` (refusals are visible in history but can never execute) → `executeMigration` recomputes the bits, asks the circuit again, and only then bumps the key version. Expiry and key rotation clear the `stateValid` bit, so a stale request is refused by the circuit rather than by a privileged check.

## Stage 2 result

On a fork of X Layer mainnet, with no real funds:

| Step | Gas | Cost |
|---|---|---|
| `createCPU` (AVAIN's own processor) | 732,268 | 0.1 BEM |
| `mint(0, 32)` NAND | 172,962 | 0.01 BEM |
| `tapeout(netlist, 6, 1)` | 269,299 | 0.0013 OKB |
| gate deploy | 340,325 | gas only |
| `eval` (10 gates) | 35,362 | free |

Circuit #1 reports `nIn 6 / nOut 1 / nState 0 / gateCount 10`, stores the netlist byte for byte, burns exactly 10 NAND, and matches the reference predicate on **64/64** inputs (3 allow).

A finding worth knowing before integrating: **TapeOut now charges `createCPU` and `mint` in BEM, not OKB**, and `mint` rejects native value outright. The published integration notes say otherwise; the chain wins.

## The policy circuit

```
allow = toRegistered ∧ permitted ∧ fromRegistered ∧ stateValid ∧ (¬isDowngrade ∨ downgradeAllowed)
```

Ten NAND gates, 70 bytes, 6 inputs / 1 output, no LATCH state. The netlist is generated and exhaustively verified by `tools/policy-circuit.mjs` (64/64 rows), re-verified in Solidity by `PolicyCircuit.t.sol`, and its keccak256 digest is **pinned in the gate constructor** — deployment reverts if the circuit on chain is not those bytes.

The circuit enforces the *logical combination* of the six facts. It does not prove the facts are true: Solidity computes them from the registries and the pair policy. This is stated in the code, the plan and (later) the UI.

## Network

| | X Layer Mainnet | X Layer Testnet |
|---|---|---|
| Chain ID | 196 | 1952 |
| RPC | `https://rpc.xlayer.tech` | `https://testrpc.xlayer.tech/terigon` |
| Gas token | OKB | OKB |
| TapeOut | deployed | **not deployed** |

## Licence

MIT for AVAIN's own code.
