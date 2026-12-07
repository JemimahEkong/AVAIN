"use client";

import { useEffect, useRef, useState } from "react";
import { useAccount, useChainId, useConnect, useDisconnect, useSwitchChain } from "wagmi";
import { Check, ChevronDown, Copy, LogOut, Wallet } from "lucide-react";

import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { APP_CHAIN_ID, appChain, isConfigured } from "@/lib/config";
import { shortAddress } from "@/lib/format";

export function WalletButton() {
  const { address, isConnected, connector } = useAccount();
  const chainId = useChainId();
  const { connectors, connectAsync, isPending } = useConnect();
  const { disconnect } = useDisconnect();
  const { switchChainAsync, isPending: switching } = useSwitchChain();

  const [connectOpen, setConnectOpen] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);
  const [error, setError] = useState(null);
  const [copied, setCopied] = useState(false);
  const menuRef = useRef(null);

  useEffect(() => {
    const open = () => setConnectOpen(true);
    window.addEventListener("avain:connect", open);
    return () => window.removeEventListener("avain:connect", open);
  }, []);

  useEffect(() => {
    if (!menuOpen) return;
    const onClick = (event) => {
      if (menuRef.current && !menuRef.current.contains(event.target)) setMenuOpen(false);
    };
    document.addEventListener("mousedown", onClick);
    return () => document.removeEventListener("mousedown", onClick);
  }, [menuOpen]);

  async function handleConnect(id) {
    setError(null);
    try {
      await connectAsync({ connector: connectors.find((c) => c.id === id) });
      setConnectOpen(false);
    } catch (e) {
      setError(e?.shortMessage || e?.message || "Could not connect.");
    }
  }

  if (!isConnected) {
    return (
      <>
        <Button size="sm" onClick={() => setConnectOpen(true)} className="h-9">
          <Wallet className="h-3.5 w-3.5" />
          Connect wallet
        </Button>
        <Dialog open={connectOpen} onOpenChange={setConnectOpen}>
          <DialogContent>
            <DialogHeader>
              <DialogTitle>Connect a wallet</DialogTitle>
              <DialogDescription>
                AVAIN has no backend and never holds a key. You sign the registry and migration calls
                yourself, on {appChain.name}.
              </DialogDescription>
            </DialogHeader>
            <div className="space-y-2">
              {connectors.map((c) => (
                <button
                  key={c.uid}
                  onClick={() => handleConnect(c.id)}
                  disabled={isPending}
                  className="flex w-full items-center justify-between rounded-md border border-line bg-surface-2/50 px-4 py-3 text-left text-sm transition-colors hover:border-mint/40 hover:bg-white/[0.04] disabled:opacity-50"
                >
                  <span className="flex items-center gap-2 font-medium">
                    <Wallet className="h-4 w-4 text-mint" />
                    {c.name}
                  </span>
                  <span className="font-mono text-[11px] uppercase tracking-wider text-white/40">
                    {c.type === "injected" ? "browser" : c.type}
                  </span>
                </button>
              ))}
            </div>
            {error && <p className="text-xs leading-relaxed text-white/70">{error}</p>}
            {!isConfigured && (
              <p className="border-l-2 border-white/25 pl-3 text-xs leading-relaxed text-white/50">
                The registry is not configured for {appChain.name} in this build. You can connect,
                but there is nothing to read or write yet.
              </p>
            )}
          </DialogContent>
        </Dialog>
      </>
    );
  }

  if (chainId !== APP_CHAIN_ID) {
    return (
      <Button
        size="sm"
        variant="outline"
        className="h-9"
        disabled={switching}
        onClick={() => switchChainAsync({ chainId: APP_CHAIN_ID }).catch(() => {})}
      >
        {switching ? "Switching…" : `Switch to ${appChain.name}`}
      </Button>
    );
  }

  return (
    <div className="relative" ref={menuRef}>
      <button
        onClick={() => setMenuOpen((v) => !v)}
        className="flex h-9 items-center gap-2 rounded-md border border-line bg-surface px-3 text-xs transition-colors hover:border-mint/35"
      >
        <span className="h-1.5 w-1.5 rounded-full bg-mint shadow-[0_0_8px_2px_rgba(152,255,224,0.45)]" />
        <span className="mono text-[12px] text-white/85">{shortAddress(address)}</span>
        <ChevronDown className="h-3 w-3 text-white/40" />
      </button>

      {menuOpen && (
        <div className="absolute right-0 z-50 mt-2 w-64 overflow-hidden rounded-lg border border-line bg-[#0C0C0D] shadow-2xl">
          <div className="border-b border-line px-4 py-3">
            <p className="label-eyebrow">Connected</p>
            <p className="mono mt-1 break-all text-[12px] text-white/80">{address}</p>
            <p className="mt-2 flex items-center gap-1.5 text-[11px] text-white/45">
              <span className="h-1 w-1 rounded-full bg-mint" />
              {appChain.name} · via {connector?.name || "wallet"}
            </p>
          </div>
          <button
            onClick={async () => {
              try {
                await navigator.clipboard.writeText(address);
                setCopied(true);
                setTimeout(() => setCopied(false), 1400);
              } catch {
                /* clipboard unavailable */
              }
            }}
            className="flex w-full items-center gap-2 px-4 py-2.5 text-sm text-white/75 transition-colors hover:bg-white/[0.05] hover:text-white"
          >
            {copied ? <Check className="h-3.5 w-3.5 text-mint" /> : <Copy className="h-3.5 w-3.5" />}
            {copied ? "Copied" : "Copy address"}
          </button>
          <button
            onClick={() => {
              disconnect();
              setMenuOpen(false);
            }}
            className="flex w-full items-center gap-2 border-t border-line px-4 py-2.5 text-sm text-white/75 transition-colors hover:bg-white/[0.05] hover:text-white"
          >
            <LogOut className="h-3.5 w-3.5" />
            Disconnect
          </button>
        </div>
      )}
    </div>
  );
}
