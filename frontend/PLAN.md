# AVAIN frontend — implementation plan (Stage 4)

## Non-negotiables inherited from Stage 3

- Every capability shown is a **declaration**, not a proof. The word "verified" is reserved
  for the on-chain TapeOut policy decision (`TapeoutPolicyGate.netlistIntact()` + `eval`).
- Nothing is mocked. If a contract address is not configured for the active chain, the UI says
  so and renders an explicit empty state — it never substitutes sample rows.
- ABIs are generated from `forge inspect` against `contracts/src`, so no function, argument or
  event exists in the UI that is not in the deployed code.
- Addresses, chain ids, RPC URLs and fees come from `lib/config.js` and on-chain reads only.

## Stack

Next.js 14.2 (App Router, JavaScript), React 18, Tailwind 3, shadcn/ui primitives
(Radix + CVA), wagmi 2, viem 2, TanStack Query 5.

## Routes

| Route | Data source | Writes |
|---|---|---|
| `/` | live counts, gate digest, `netlistIntact` | — |
| `/overview` | scheme catalogue, subjects by kind, declarations, request count, latest activity | — |
| `/accounts` | `listSubjects` filtered by `SubjectKind.Account`, search | — |
| `/accounts/[address]` | `subjectInfo`, `capabilitiesOf`, `declarationOf`, activity filtered by subject | `declare`, `revoke`, `setActiveScheme` (own account) |
| `/contracts` | `listSubjects` filtered by `SubjectKind.Contract` | — |
| `/contracts/[address]` | same detail view, `isRegistrar` for the connected wallet | `declareFor` (registrar only) |
| `/compatibility` | `capabilitiesOf` × 2, `compatibility(a,b)` | — |
| `/migration` | `subjectInfo`, `previewMigrationDetailed` per target, `previewRequest` per request | `requestMigration`, `executeMigration`, `cancelMigration` |
| `/activity` | `ActivityLog.recent(256)` | — |

## Data layer

- `useReadContracts` / `useReadContract` with an explicit `chainId` (the configured app chain),
  so browsing works while disconnected and never reads the wrong chain.
- `useTx` wraps simulate → write → receipt, decodes custom errors into plain language, tracks
  and exposes the hash, and invalidates the read cache on confirmation.
- Chain-specific reads are batched: one multicall for the subject list, one per scheme table.

## Known limitation carried into the UI

`ActivityLog.Entry` stores `(timestamp, kind, subject, a, b, ref)` and **no transaction hash**.
The public RPC caps `eth_getLogs` at 100 blocks, so the hash cannot be recovered after the fact.
Activity rows therefore link to the subject and request they concern, and a clearly labelled
"this session" panel lists transactions this browser actually sent, with explorer links.
Adding a hash to `ActivityLog` is a Stage 5 contract change, not something to fake here.

## Design

Black `#000000`, white `#FFFFFF`, charcoal `#0B0B0C`/`#121214`, borders `#1F1F22`, mint
`#98FFE0` as the only accent. Inter for UI, JetBrains Mono for addresses and bytes. Slow mint
radial glows at low opacity, a fine grid, CSS-only motion, all disabled under
`prefers-reduced-motion`.
