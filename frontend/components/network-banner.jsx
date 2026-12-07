"use client";

import { useAccount, useChainId, useSwitchChain } from "wagmi";
import { ArrowRight } from "lucide-react";

import { Button } from "@/components/ui/button";
import { APP_CHAIN_ID, appChain, isConfigured, tapeoutAvailable } from "@/lib/config";

export function NetworkBanner() {
  const { isConnected } = useAccount();
  const chainId = useChainId();
  const { switchChainAsync, isPending } = useSwitchChain();

  const wrongChain = isConnected && chainId !== APP_CHAIN_ID;

  if (!wrongChain && tapeoutAvailable && isConfigured) return null;

  return (
    <div className="border-b border-line bg-surface">
      <div className="container flex flex-col gap-3 py-3 text-xs sm:flex-row sm:items-center sm:justify-between">
        <p className="text-white/65">
          {!isConfigured && (
            <>
              This build has no registry addresses for <span className="text-white">{appChain.name}</span>.
              Every page shows an explicit not-deployed state instead of sample data.
            </>
          )}
          {isConfigured && !tapeoutAvailable && (
            <>
              TapeOut is not deployed on {appChain.name}. Capability data is live; migration policy
              checks are unavailable here.
            </>
          )}
          {isConfigured && tapeoutAvailable && wrongChain && (
            <>
              Your wallet is on another network. Reads target {appChain.name}; writes need the same
              network.
            </>
          )}
        </p>
        {wrongChain && (
          <Button
            size="sm"
            variant="outline"
            disabled={isPending}
            onClick={() => switchChainAsync({ chainId: APP_CHAIN_ID }).catch(() => {})}
          >
            Switch to {appChain.name}
            <ArrowRight className="h-3 w-3" />
          </Button>
        )}
      </div>
    </div>
  );
}
