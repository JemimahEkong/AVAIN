"use client";

import { useState } from "react";

import { EmptyState } from "@/components/empty-state";
import { ErrorNote } from "@/components/error-note";
import { NotDeployed } from "@/components/not-deployed";
import { PageHeader } from "@/components/page-header";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { isConfigured } from "@/lib/config";
import { useSchemes } from "@/lib/hooks";
import { isAddress, shortAddress } from "@/lib/format";
import { describeError } from "@/lib/errors";
import { useReadContracts } from "wagmi";
import { read } from "@/lib/contracts";
import { Skeleton } from "@/components/ui/skeleton";

export default function CompatibilityPage() {
  const schemes = useSchemes();

  const [searchA, setSearchA] = useState("");
  const [searchB, setSearchB] = useState("");
  const [submitted, setSubmitted] = useState(false);

  const enabled = isConfigured && submitted && searchA && searchB;

  const contracts = enabled
    ? [
        read("capabilityRegistry", "capabilitiesOf", [searchA.trim()]),
        read("capabilityRegistry", "capabilitiesOf", [searchB.trim()]),
      ]
    : [];

  const { data, isError, error } = useReadContracts({
    contracts,
    query: { enabled, refetchInterval: 15_000 },
  });

  const capsA = data?.[0]?.result;
  const capsB = data?.[1]?.result;

  const sharedIds = capsA && capsB
    ? (capsA.ids || []).filter((id) => (capsB.ids || []).includes(id))
    : [];
  const sharedLevels = sharedIds.map((id) => Number(schemes.byId.get(id)?.level || 0));
  const allow = sharedIds.length > 0;

  if (!isConfigured) {
    return <NotDeployed />;
  }

  return (
    <div>
      <PageHeader
        eyebrow="Compatibility"
        title="Account–Contract Compatibility"
        description="Enter an account address and a contract address. The UI reads live declarations from both and tells you whether they share a scheme."
        actions={undefined}
      />

      <div className="container py-8">
        <form className="grid gap-4 md:grid-cols-3 sm:grid-cols-2 md:max-w-xl">
          <div>
            <label htmlFor="account" className="label-eyebrow">Account address</label>
            <Input
              id="account"
              type="text"
              placeholder="0x…"
              value={searchA}
              onChange={(e) => setSearchA(e.target.value)}
              aria-label="Account address"
            />
          </div>
          <div>
            <label htmlFor="contract" className="label-eyebrow">Contract address</label>
            <Input
              id="contract"
              type="text"
              placeholder="0x…"
              value={searchB}
              onChange={(e) => setSearchB(e.target.value)}
              aria-label="Contract address"
            />
          </div>
          <button
            type="button"
            disabled={!searchA || !searchB}
            className="flex items-center justify-center gap-2 w-full rounded-md border border-line bg-mint/10 text-mint px-4 py-2.5 text-sm transition-colors disabled:opacity-50"
            onClick={() => setSubmitted(true)}
          >
            Check compatibility
          </button>
        </form>

        {isError && (
          <ErrorNote error={error} title="Could not read capabilities" />
        )}

        {submitted && !isError && (
          <div className="mt-8 border border-line rounded-lg bg-surface p-6">
            <h2 className="text-[13.5px] font-medium text-white mb-4">Compatibility verdict</h2>
            <div className="flex items-center gap-2 mb-2">
              {allow ? (
                <Badge variant="solid">allowed by policy circuit</Badge>
              ) : (
                <Badge variant="outline">denied by policy circuit</Badge>
              )}
            </div>

            {sharedIds.length > 0 ? (
              <ul className="divide-y divide-line/60 mt-4">
                {sharedIds.map((id, i) => (
                  <li key={id} className="flex items-center gap-4 rounded-md border border-line/70 bg-surface px-4 py-2.5 text-[11px] leading-relaxed text-white/40">
                    <span className="mono text-[10px] text-white/25">{id}</span>
                    <span className="text-[12px] text-white/70">{Number(sharedLevels[i] || 0)}</span>
                    <span className="text-[11px] text-white/40">shared</span>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="mt-4 text-sm text-white/40">
                No shared schemes. Neither account declares a scheme the other also declares.
              </p>
            )}

            <div className="mt-4 text-[11px] text-white/50">
              {allow
                ? "These subjects declare at least one scheme in common and the policy circuit authorises migration from the source to the target."
                : "These subjects do not share a compatible scheme pair, or the policy circuit has denied the migration. The six bit values shown are the reasons the circuit decided."}
            </div>
          </div>
        )}

        <div className="mt-6">
          <button
            type="button"
            onClick={() => {
              setSearchA("");
              setSearchB("");
              setSubmitted(false);
            }}
            className="text-[11px] text-white/40 transition-colors hover:text-mint"
          >
            Reset
          </button>
        </div>
      </div>
    </div>
  );
}
