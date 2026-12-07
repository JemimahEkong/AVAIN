"use client";

import Link from "next/link";

import { Skeleton } from "@/components/ui/skeleton";
import { useGateHealth, useSchemes, useSubjects } from "@/lib/hooks";
import { isConfigured } from "@/lib/config";

function Cell({ label, value, detail, loading, href }) {
  const content = (
    <div className="group relative px-5 py-4">
      <p className="label-eyebrow">{label}</p>
      {loading ? (
        <Skeleton className="mt-3 h-7 w-16" />
      ) : (
        <p className="mt-2.5 font-mono text-[22px] leading-none text-white">{value}</p>
      )}
      <p className="mt-2 text-[11px] leading-relaxed text-white/35">{detail}</p>
    </div>
  );
  return href ? <Link href={href}>{content}</Link> : content;
}

export function LandingStats() {
  const schemes = useSchemes();
  const subjects = useSubjects();
  const gate = useGateHealth();

  if (!isConfigured) {
    return (
      <div className="rounded-lg border border-line bg-surface px-5 py-4 text-sm leading-relaxed text-white/50">
        <span className="text-white/80">Live data unavailable.</span> No registry addresses are
        configured for this network in this build, so the app shows nothing rather than invented
        numbers. Deploy the stack and set the addresses in <span className="mono text-[12px] text-mint/80">lib/config.js</span>.
      </div>
    );
  }

  const accounts = subjects.subjects.filter((s) => s.kind === 1).length;
  const contracts = subjects.subjects.filter((s) => s.kind === 2).length;

  return (
    <div className="grid grid-cols-2 divide-line overflow-hidden rounded-lg border border-line bg-surface md:grid-cols-4 md:divide-x">
      <Cell
        label="Schemes"
        value={schemes.isLoading ? "—" : schemes.schemes.length}
        detail="in the canonical catalogue"
        loading={schemes.isLoading}
        href="/overview"
      />
      <Cell
        label="Subjects"
        value={subjects.isLoading ? "—" : subjects.total}
        detail={`${accounts} accounts · ${contracts} contracts`}
        loading={subjects.isLoading}
        href="/accounts"
      />
      <Cell
        label="Migration requests"
        value={gate.isLoading ? "—" : gate.requestCount}
        detail="evaluated by the circuit"
        loading={gate.isLoading}
        href="/migration"
      />
      <Cell
        label="Policy circuit"
        value={gate.circuitId ? `#${gate.circuitId}` : "—"}
        detail={gate.intact === false ? "netlist changed since deploy" : "netlist digest pinned"}
        loading={gate.isLoading}
        href="/overview"
      />
    </div>
  );
}
