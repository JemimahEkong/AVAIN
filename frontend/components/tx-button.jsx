"use client";

import { useEffect, useRef, useState } from "react";
import { useAccount, useChainId, useSimulateContract, useSwitchChain, useWaitForTransactionReceipt, useWriteContract } from "wagmi";
import { ArrowUpRight, Loader2 } from "lucide-react";

import { Button } from "@/components/ui/button";
import { APP_CHAIN_ID, appChain, explorerTxUrl, isConfigured } from "@/lib/config";
import { contract } from "@/lib/contracts";
import { describeError } from "@/lib/errors";
import { shortHash } from "@/lib/format";
import { addSessionEntry } from "@/lib/session";

/**
 * One write path for the whole app: simulate → send → wait → confirm.
 * The decoded revert reason is shown instead of a raw wallet error, and the
 * hash is always visible with an explorer link.
 */
export function TxButton({
  contractName,
  functionName,
  args = [],
  children,
  onSuccess,
  successMessage = "Confirmed on chain.",
  className,
  variant = "default",
  size = "default",
  disabled = false,
  label,
}) {
  const { address, isConnected } = useAccount();
  const chainId = useChainId();
  const { switchChainAsync, isPending: switching } = useSwitchChain();

  const [hash, setHash] = useState(null);
  const [phase, setPhase] = useState("idle"); // idle | signing | pending | confirmed | failed
  const [error, setError] = useState(null);
  const firedRef = useRef(false);
  const onSuccessRef = useRef(onSuccess);
  onSuccessRef.current = onSuccess;

  const target = contract(contractName);
  const onRightChain = chainId === APP_CHAIN_ID;
  const ready = isConfigured && Boolean(target) && isConnected && onRightChain && !disabled;

  const simulation = useSimulateContract({
    address: target?.address,
    abi: target?.abi,
    functionName,
    args,
    chainId: APP_CHAIN_ID,
    query: { enabled: ready, retry: false },
  });

  const { writeContractAsync } = useWriteContract();

  const receipt = useWaitForTransactionReceipt({
    hash: hash || undefined,
    chainId: APP_CHAIN_ID,
    query: { enabled: Boolean(hash) },
  });

  useEffect(() => {
    if (!hash) return;
    if (receipt.isSuccess && !firedRef.current) {
      firedRef.current = true;
      setPhase("confirmed");
      addSessionEntry({ hash, chainId: APP_CHAIN_ID, label: successMessage });
      onSuccessRef.current?.();
    }
    if (receipt.isError) {
      setPhase("failed");
      setError(describeError(receipt.error));
    }
  }, [receipt.isSuccess, receipt.isError, receipt.error, hash, successMessage]);

  const simError = simulation.error ? describeError(simulation.error) : null;

  async function handleClick() {
    setError(null);
    if (!isConnected) {
      window.dispatchEvent(new Event("avain:connect"));
      return;
    }
    if (!onRightChain) {
      try {
        await switchChainAsync({ chainId: APP_CHAIN_ID });
      } catch (e) {
        setError(describeError(e));
      }
      return;
    }
    if (!simulation.data) {
      if (simError) setError(simError);
      return;
    }

    firedRef.current = false;
    setPhase("signing");
    try {
      const txHash = await writeContractAsync(simulation.data.request);
      setHash(txHash);
      setPhase("pending");
    } catch (e) {
      setPhase("failed");
      setError(describeError(e));
    }
  }

  const buttonLabel = (() => {
    if (label) return label;
    if (!isConfigured) return "Registry not deployed";
    if (!isConnected) return "Connect wallet";
    if (!onRightChain) return switching ? "Switching…" : `Switch to ${appChain.name}`;
    if (phase === "signing") return "Confirm in wallet…";
    if (phase === "pending") return "Waiting for confirmation…";
    if (phase === "confirmed") return "Done";
    return children;
  })();

  const busy = switching || phase === "signing" || phase === "pending";

  return (
    <div className={className}>
      <Button
        variant={variant}
        size={size}
        onClick={handleClick}
        disabled={(!isConnected && !isConfigured) || disabled || busy || (isConnected && onRightChain && !simulation.data && !switching)}
        className="w-full sm:w-auto"
      >
        {busy && <Loader2 className="animate-spin" />}
        {buttonLabel}
      </Button>

      <div aria-live="polite" className="mt-2 space-y-2 text-xs">
        {simError && phase === "idle" && (
          <p className="flex items-start gap-2 border-l-2 border-white/30 pl-3 text-white/70">
            This call would revert: {simError}
          </p>
        )}
        {error && (
          <p className="flex items-start gap-2 border-l-2 border-mint/60 pl-3 text-white/80">{error}</p>
        )}
        {phase === "pending" && hash && (
          <p className="flex flex-wrap items-center gap-2 text-white/60">
            Pending
            <span className="mono text-white/80">{shortHash(hash)}</span>
          </p>
        )}
        {(phase === "pending" || phase === "confirmed") && hash && (
          <a
            href={explorerTxUrl(hash)}
            target="_blank"
            rel="noreferrer"
            className="inline-flex items-center gap-1 text-mint hover:underline"
          >
            View transaction <ArrowUpRight className="h-3 w-3" />
          </a>
        )}
        {phase === "confirmed" && <p className="text-white/70">{successMessage}</p>}
      </div>
    </div>
  );
}
