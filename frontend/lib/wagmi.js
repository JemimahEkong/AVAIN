import { createConfig, http } from "wagmi";
import { injected, walletConnect } from "wagmi/connectors";

import { WAGMI_CHAINS } from "./config";

const projectId = process.env.NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID;

const connectors = [injected({ shimDisconnect: true })];
if (projectId) {
  connectors.push(walletConnect({ projectId, showQrModal: true }));
}

/**
 * One config, chains from lib/config.js only. Reads always pass an explicit
 * chainId so a wallet connected to the wrong network cannot produce them.
 */
export const wagmiConfig = createConfig({
  chains: WAGMI_CHAINS,
  connectors,
  transports: Object.fromEntries(
    WAGMI_CHAINS.map((chain) => [chain.id, http(chain.rpcUrls.default.http[0])])
  ),
  ssr: true,
});
