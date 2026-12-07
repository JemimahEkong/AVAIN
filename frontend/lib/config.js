import { defineChain } from "viem";

/**
 * Single source of truth for every chain-dependent value in the app.
 * No component hard-codes an address, a chain id or an explorer URL.
 */

export const xlayerMainnet = defineChain({
  id: 196,
  name: "X Layer",
  nativeCurrency: { name: "OKB", symbol: "OKB", decimals: 18 },
  rpcUrls: {
    default: { http: ["https://rpc.xlayer.tech"] },
  },
  blockExplorers: {
    default: { name: "OKLink", url: "https://www.oklink.com/x-layer/evm" },
  },
});

export const xlayerTestnet = defineChain({
  id: 1952,
  name: "X Layer Testnet",
  nativeCurrency: { name: "OKB", symbol: "OKB", decimals: 18 },
  rpcUrls: {
    default: { http: ["https://testrpc.xlayer.tech/terigon"] },
  },
  blockExplorers: {
    default: { name: "OKLink Testnet", url: "https://www.oklink.com/x-layer-testnet" },
  },
  testnet: true,
});

/** Local Anvil (or a fork of mainnet). Included only when configured. */
export const anvil = defineChain({
  id: 31337,
  name: "Anvil",
  nativeCurrency: { name: "OKB", symbol: "OKB", decimals: 18 },
  rpcUrls: {
    default: { http: [process.env.NEXT_PUBLIC_LOCAL_RPC || "http://127.0.0.1:8545"] },
  },
  blockExplorers: process.env.NEXT_PUBLIC_LOCAL_EXPLORER
    ? { default: { name: "Local explorer", url: process.env.NEXT_PUBLIC_LOCAL_EXPLORER } }
    : undefined,
});

const CHAINS = {
  196: xlayerMainnet,
  1952: xlayerTestnet,
  31337: anvil,
};

/** The chain this deployment talks to. Reads always target it, wallet or not. */
export const APP_CHAIN_ID = Number(process.env.NEXT_PUBLIC_CHAIN_ID || 196);
export const appChain = CHAINS[APP_CHAIN_ID] || xlayerMainnet;

/** Optional second network offered in the wallet switcher. */
const SECONDARY_CHAIN_ID = Number(process.env.NEXT_PUBLIC_SECONDARY_CHAIN_ID || 0);
export const secondaryChain = CHAINS[SECONDARY_CHAIN_ID] || null;

export const WAGMI_CHAINS = [
  appChain,
  ...(secondaryChain && secondaryChain.id !== appChain.id ? [secondaryChain] : []),
];

/**
 * Env vars must be read with *static* member expressions. Next only inlines
 * `process.env.NEXT_PUBLIC_X` verbatim into the client bundle; a computed read
 * such as process.env[`NEXT_PUBLIC_X_${chainId}`] is left in the output, and in
 * the browser `process.env` is empty, so every address resolved to "".
 * Hence one explicit, literal entry per supported chain id.
 */
const ENV_BY_CHAIN = {
  196: {
    activityLog: process.env.NEXT_PUBLIC_ACTIVITY_LOG_ADDRESS_196 || "",
    schemeRegistry: process.env.NEXT_PUBLIC_SCHEME_REGISTRY_ADDRESS_196 || "",
    capabilityRegistry: process.env.NEXT_PUBLIC_CAPABILITY_REGISTRY_ADDRESS_196 || "",
    migrationManager: process.env.NEXT_PUBLIC_MIGRATION_MANAGER_ADDRESS_196 || "",
    policyGate: process.env.NEXT_PUBLIC_POLICY_GATE_ADDRESS_196 || "",
    processor: process.env.NEXT_PUBLIC_TAPEOUT_PROCESSOR_ADDRESS_196 || "",
    circuitId: process.env.NEXT_PUBLIC_TAPEOUT_CIRCUIT_ID_196 || "",
  },
  31337: {
    activityLog: process.env.NEXT_PUBLIC_ACTIVITY_LOG_ADDRESS_31337 || "",
    schemeRegistry: process.env.NEXT_PUBLIC_SCHEME_REGISTRY_ADDRESS_31337 || "",
    capabilityRegistry: process.env.NEXT_PUBLIC_CAPABILITY_REGISTRY_ADDRESS_31337 || "",
    migrationManager: process.env.NEXT_PUBLIC_MIGRATION_MANAGER_ADDRESS_31337 || "",
    policyGate: process.env.NEXT_PUBLIC_POLICY_GATE_ADDRESS_31337 || "",
    processor: process.env.NEXT_PUBLIC_TAPEOUT_PROCESSOR_ADDRESS_31337 || "",
    circuitId: process.env.NEXT_PUBLIC_TAPEOUT_CIRCUIT_ID_31337 || "",
  },
};

const EMPTY_DEPLOYMENT = {
  activityLog: "",
  schemeRegistry: "",
  capabilityRegistry: "",
  migrationManager: "",
  policyGate: "",
  processor: "",
  circuitId: "",
};

function readEnv(chainId) {
  return ENV_BY_CHAIN[chainId] || EMPTY_DEPLOYMENT;
}

export const deployment = readEnv(APP_CHAIN_ID);

export const DEPLOYMENT_KEYS = [
  "activityLog",
  "schemeRegistry",
  "capabilityRegistry",
  "migrationManager",
  "policyGate",
];

/** True only when every contract the UI reads is configured for this chain. */
export const isConfigured = DEPLOYMENT_KEYS.every((key) => Boolean(deployment[key]));

/**
 * TapeOut is deployed on X Layer mainnet only (the testnet factory has no code).
 * A local Anvil fork of mainnet also has it. The app states this rather than
 * offering a policy check it cannot perform.
 */
export const tapeoutAvailable = APP_CHAIN_ID === 196 || APP_CHAIN_ID === 31337;

export function explorerAddressUrl(address, chain = appChain) {
  const base = chain.blockExplorers?.default?.url;
  if (!base || !address) return null;
  return `${base}/address/${address}`;
}

export function explorerTxUrl(hash, chain = appChain) {
  const base = chain.blockExplorers?.default?.url;
  if (!base || !hash) return null;
  return `${base}/tx/${hash}`;
}

export const APP_CHAIN_NAME = appChain.name;
