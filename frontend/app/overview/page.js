"use client";

import Link from "next/link";
import { ArrowRight, Check, Minus } from "lucide-react";

import { ActivityFeed } from "@/components/activity-feed";
import { Address } from "@/components/address";
import { EmptyState } from "@/components/empty-state";
import { ErrorNote } from "@/components/error-note";
import { NotDeployed } from "@/components/not-deployed";
import { PageHeader } from "@/components/page-header";
import { StatCard } from "@/components/stat-card";
import { Badge } from "@/components/ui/badge";
import { Skeleton } from "@/components/ui/skeleton";
import { APP_CHAIN_NAME, isConfigured } from "@/lib/config";
import { useActivity, useGateHealth, useSchemes, useSubjects } from "@/lib/hooks";
import { relativeTime } from "@/lib/format";

export default function OverviewPage() {
  const schemes = useSchemes();
  const subjects = useSubjects();
  const activity = useActivity(200);
  const gate = useGateHealth();

  const accounts = subjects.subjects.filter((s) => s.kind === 1);
  const contracts = subjects.subjects.filter((s) => s.kind === 2);
  const declarations = subjects.subjects.reduce((sum, s) => sum + (s.declarations || 0), 0);
  const entries = activity.data || [];

  const migrationEntries = entries.filter((e) => Number(e.kind) >= 6);
  const denied = migrationEntries.filter((e) => Number(e.kind) === 7).length;
  const executed = migrationEntries.filter((e) => Number(e.kind) === 8).length;

  return (
    <div>
      <PageHeader
        eyebrow={`Registry · ${APP_CHAIN_NAME}`}
        title="Overview"
        description="Live state of the capability registry: what exists, what has been declared, and what the policy circuit has decided."
        actions={
          <Badge variant="outline">
            {activity.isFetching || schemes.isFetching ? "Refreshing" : "Live reads"}
          </Badge>
        }
      />

      <div className="container py-10">
        {!isConfigured ? (
          <NotDeployed />
        ) : (
          <>
            {(schemes.isError || subjects.isError) && (
              <div className="mb-6">
                <ErrorNote error={schemes.error || subjects.error} title="Could not read the registry" />
              </div>
            )}

            <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
              <StatCard
                label="Schemes"
                value={schemes.schemes.length}
                detail="canonical catalogue, levels 1–100"
                loading={schemes.isLoading}
                href="/overview#schemes"
              />
              <StatCard
                label="Accounts"
                value={accounts.length}
                detail="with at least one declaration"
                loading={subjects.isLoading}
                href="/accounts"
              />
              <StatCard
                label="Contracts"
                value={contracts.length}
                detail="registered as capability subjects"
                loading={subjects.isLoading}
                href="/contracts"
              />
              <StatCard
                label="Declarations"
                value={declarations}
                detail="capability records on chain"
                loading={subjects.isLoading}
              />
            </div>

            <div className="mt-4 grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
              <StatCard
                label="Migration requests"
                value={gate.requestCount}
                detail={`${executed} executed · ${denied} denied in the latest ${entries.length || 0} events`}
                loading={gate.isLoading}
                href="/migration"
              />
              <StatCard
                label="Policy circuit"
                value={gate.circuitId ? `#${gate.circuitId}` : "—"}
                detail="TapeOut netlist, 6 in / 1 out"
                loading={gate.isLoading}
              />
              <StatCard
                label="Netlist"
                value={gate.intact === null ? "—" : gate.intact ? "Pinned" : "Drifted"}
                detail={
                  gate.intact
                    ? "digest matches the deployment pin"
                    : gate.intact === false
                      ? "on-chain netlist no longer matches"
                      : "digest unavailable"
                }
                loading={gate.isLoading}
              />
              <StatCard
                label="Activity buffer"
                value={entries.length}
                detail="entries readable from the ring buffer"
                loading={activity.isLoading}
                href="/activity"
              />
            </div>

            <div className="mt-10 grid gap-4 lg:grid-cols-[1.15fr_0.85fr]">
              {/* scheme catalogue */}
              <section id="schemes" className="rounded-lg border border-line bg-surface">
                <header className="flex items-center justify-between border-b border-line px-4 py-3.5">
                  <div>
                    <h2 className="text-sm font-medium text-white">Scheme catalogue</h2>
                    <p className="mt-0.5 text-[11px] text-white/35">
                      Higher level = stronger ranking. A ranking is an operator decision, not a proof.
                    </p>
                  </div>
                  <span className="mono text-[11px] text-white/30">{schemes.schemes.length} total</span>
                </header>

                {schemes.isLoading ? (
                  <div className="space-y-3 p-4">
                    {[...Array(4)].map((_, i) => (
                      <Skeleton key={i} className="h-10 w-full" />
                    ))}
                  </div>
                ) : schemes.schemes.length === 0 ? (
                  <EmptyState compact title="No schemes registered">
                    The catalogue is empty, so no subject can declare a capability.
                  </EmptyState>
                ) : (
                  <ul className="divide-y divide-line/60">
                    {schemes.schemes.map((scheme) => (
                      <li key={scheme.id} className="flex items-center gap-4 px-4 py-3">
                        <span className="mono w-8 shrink-0 text-[11px] text-white/25">
                          {String(scheme.level).padStart(2, "0")}
                        </span>
                        <div className="min-w-0 flex-1">
                          <p className="truncate text-[13px] text-white/85">{scheme.name}</p>
                          <p className="mono truncate text-[10px] text-white/25">{scheme.id}</p>
                        </div>
                        {scheme.active ? (
                          <Badge variant="default">
                            <Check className="h-2.5 w-2.5" /> active
                          </Badge>
                        ) : (
                          <Badge variant="muted">
                            <Minus className="h-2.5 w-2.5" /> disabled
                          </Badge>
                        )}
                      </li>
                    ))}
                  </ul>
                )}
              </section>

              {/* recent activity */}
              <section className="rounded-lg border border-line bg-surface">
                <header className="flex items-center justify-between border-b border-line px-4 py-3.5">
                  <h2 className="text-sm font-medium text-white">Recent activity</h2>
                  <Link
                    href="/activity"
                    className="group inline-flex items-center gap-1 text-[11px] text-white/40 transition-colors hover:text-mint"
                  >
                    All events
                    <ArrowRight className="h-3 w-3 transition-transform group-hover:translate-x-0.5" />
                  </Link>
                </header>

                {activity.isLoading ? (
                  <div className="space-y-3 p-4">
                    {[...Array(5)].map((_, i) => (
                      <Skeleton key={i} className="h-9 w-full" />
                    ))}
                  </div>
                ) : entries.length === 0 ? (
                  <EmptyState compact title="No events yet">
                    Declarations, rotations and migrations will appear here.
                  </EmptyState>
                ) : (
                  <ActivityFeed entries={entries} schemesById={schemes.byId} limit={8} />
                )}

                {gate.processor && (
                  <div className="border-t border-line px-4 py-3 text-[11px] leading-relaxed text-white/35">
                    Processor <Address address={gate.processor} />
                    <span className="mx-2 text-white/15">·</span>
                    digest{" "}
                    <span className="mono text-white/45">
                      {gate.digest ? `${gate.digest.slice(0, 10)}…${gate.digest.slice(-6)}` : "—"}
                    </span>
                  </div>
                )}
              </section>
            </div>

            <p className="mt-6 text-[11px] leading-relaxed text-white/30">
              Last read {relativeTime(Math.floor(Date.now() / 1000))}. All values are contract state
              on {APP_CHAIN_NAME}; nothing on this page is cached off chain.
            </p>
          </>
        )}
      </div>
    </div>
  );
}
