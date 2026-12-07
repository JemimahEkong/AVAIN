import schemeRegistryAbi from "./abis/SchemeRegistry.json";
import capabilityRegistryAbi from "./abis/CapabilityRegistry.json";
import migrationManagerAbi from "./abis/MigrationManager.json";
import activityLogAbi from "./abis/ActivityLog.json";
import policyGateAbi from "./abis/TapeoutPolicyGate.json";

import { APP_CHAIN_ID, deployment } from "./config";

/**
 * ABIs are generated with `forge inspect <Contract> abi` against contracts/src.
 * Nothing here is hand-written, so the UI can only call functions that exist.
 */
export const CONTRACTS = {
  schemeRegistry: { abi: schemeRegistryAbi, address: deployment.schemeRegistry },
  capabilityRegistry: { abi: capabilityRegistryAbi, address: deployment.capabilityRegistry },
  migrationManager: { abi: migrationManagerAbi, address: deployment.migrationManager },
  activityLog: { abi: activityLogAbi, address: deployment.activityLog },
  policyGate: { abi: policyGateAbi, address: deployment.policyGate },
};

export function contract(name) {
  const entry = CONTRACTS[name];
  if (!entry || !entry.address) return null;
  return { address: entry.address, abi: entry.abi, chainId: APP_CHAIN_ID };
}

/** Read batch descriptor; null address yields a skipped (enabled:false) read. */
export function read(name, functionName, args = []) {
  const c = contract(name);
  return {
    address: c?.address,
    abi: c?.abi || CONTRACTS[name].abi,
    functionName,
    args,
    chainId: APP_CHAIN_ID,
  };
}

export function hasContract(name) {
  return Boolean(CONTRACTS[name]?.address);
}

/** Enums mirror the Solidity definitions exactly. */
export const SubjectKind = { None: 0, Account: 1, Contract: 2 };
export const VerificationStatus = { Unverified: 0, Attested: 1 };
export const RequestStatus = {
  0: "None",
  1: "Pending",
  2: "Executed",
  3: "Cancelled",
  4: "Denied",
  5: "Superseded",
};

export const ACTIVITY_KINDS = [
  "SchemeRegistered",
  "SchemeUpdated",
  "SchemeStatusChanged",
  "CapabilityDeclared",
  "CapabilityRevoked",
  "ActiveSchemeChanged",
  "MigrationRequested",
  "MigrationDenied",
  "MigrationExecuted",
  "MigrationCancelled",
];

/**
 * The six policy bits, in the order MigrationManager packs them.
 * Kept here so the UI labels the same gates the circuit does.
 */
export const POLICY_BITS = [
  { index: 0, key: "targetActive", label: "Target scheme is active", detail: "The destination scheme is registered and enabled in the catalogue." },
  { index: 1, key: "permitted", label: "Pair policy permits this direction", detail: "The registry owner allows migrations from this scheme to the target." },
  { index: 2, key: "isDowngrade", label: "This is a downgrade", detail: "The target scheme's strength level is below the current scheme's level." },
  { index: 3, key: "downgradeAllowed", label: "Downgrades are authorised for this pair", detail: "Only consulted when the migration is a downgrade." },
  { index: 4, key: "sourceDeclared", label: "Source capability is still declared", detail: "The account still declares the scheme it is migrating away from." },
  { index: 5, key: "stateValid", label: "Request is fresh", detail: "Key version and source scheme are unchanged and the request has not expired." },
];
