"use client";

import { useMemo } from "react";
import Link from "next/link";
import { Search } from "lucide-react";

import { EmptyState } from "@/components/empty-state";
import { ErrorNote } from "@/components/error-note";
import { NotDeployed } from "@/components/not-deployed";
import { PageHeader } from "@/components/page-header";
import { Badge } from "@/components/ui/badge";
import { Skeleton } from "@/components/ui/skeleton";
import { isConfigured } from "@/lib/config";
import { useSchemes, useSubjects } from "@/lib/hooks";
import { shortAddress } from "@/lib/format";

export default function ContractsPage() {
  const schemes = useSchemes();
  const { subjects, total } = useSubjects();

  return (
    <div>
      <PageHeader
        eyebrow="Contracts"
        title="Contracts"
        description="Contracts (addresses with code) that have declared capabilities. Filter by kind and read their supported schemes."
        actions={undefined}
      />

      <div className="container py-8">
        {!isConfigured ? (
          <NotDeployed />
        ) : (
          <>
            {(schemes.isError || subjects.isError || subjects.isLoading) && (
              <div className="mt-6">
                {(schemes.isError ? <ErrorNote error={schemes.error} /> : null)}
                {(subjects.isError ? <ErrorNote error={subjects.error} /> : null)}
                {(subjects.isLoading && !subjects.isError ? (
                  <p className="mt-4 text-sm text-white/50">Loading subjects…</p>
                ) : null)}
              </div>
            )}

            {schemes.isLoading ? (
              <div className="space-y-3 p-4">
                {[...Array(6)].map((_, i) => (
                  <Skeleton key={i} className="h-10 w-full" />
                ))}
              </div>
            ) : schemes.schemes.length === 0 ? (
              <EmptyState compact title="No schemes registered">
                No capabilities have been declared yet, so there are no contracts to display.
              </EmptyState>
            ) : (
              <>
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
                            <span className="h-2.5 w-2.5" /> active
                          </Badge>
                        ) : (
                          <Badge variant="muted">
                            <span className="h-2.5 w-2.5" /> disabled
                          </Badge>
                        )}
                      </li>
                    ))}
                  </ul>
                </section>

                {/* contract list */}
                <section className="mt-8 rounded-lg border border-line bg-surface">
                  <header className="flex items-center justify-between border-b border-line px-4 py-3.5">
                    <h2 className="text-sm font-medium text-white">Contracts</h2>
                    <p className="mt-0.5 text-[11px] text-white/35">
                      Declared capabilities per contract, registered as capability subjects.
                    </p>
                  </header>

                  {subjects.length === 0 ? (
                    <EmptyState compact title="No contracts registered">
                      No contracts have declared capabilities yet. After a subject declares a capability,
                      it appears here.
                    </EmptyState>
                  ) : (
                    <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
                      {subjects
                        .filter((s) => s.kind === 2) // only contract kind
                        .map((row) => {
                          const scheme = schemes.byId.get(row.activeScheme);
                          return (
                            <div
                              key={row.address}
                              className="rounded-lg border border-line bg-surface p-5"
                            >
                              <Link
                                href={`/accounts/${row.address}`}
                                className="flex items-center gap-3 text-[13px] text-white/85 transition-colors hover:text-mint"
                              >
                                <span className="mono text-[12px]">{shortAddress(
                                  row.address
                                )}</span>
                                <div className="min-w-0">
                                  {scheme ? (
                                    <p className="truncate text-[13px] text-white/85">
                                      {scheme.name}
                                    </p>
                                  ) : (
                                    <p className="text-[12px] text-white/35">—</p>
                                  )}
                                </div>
                                <p className="mt-2 text-[11px] text-white/40">
                                  v{row.keyVersion}
                                </p>
                              </Link>
                            </div>
                          );
                        })}
                    </div>
                  )}
                </section>
              </>
            )}
          </>
        )}
      </div>
    </div>
  );
}
