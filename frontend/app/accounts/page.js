"use client";

import { useMemo, useState } from "react";
import Link from "next/link";
import { Search } from "lucide-react";

import { Address } from "@/components/address";
import { EmptyState } from "@/components/empty-state";
import { ErrorNote } from "@/components/error-note";
import { NotDeployed } from "@/components/not-deployed";
import { PageHeader } from "@/components/page-header";
import { SchemeBadge } from "@/components/scheme-badge";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import { isConfigured } from "@/lib/config";
import { useSchemes, useSubjects } from "@/lib/hooks";
import { shortAddress } from "@/lib/format";

export default function AccountsPage() {
  const [query, setQuery] = useState("");
  const schemes = useSchemes();
  const subjects = useSubjects();

  const rows = useMemo(() => {
    const q = query.trim().toLowerCase();
    return subjects.subjects
      .filter((s) => s.kind === 1)
      .filter((s) => (q ? s.address.toLowerCase().includes(q) : true))
      .sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
  }, [subjects.subjects, query]);

  return (
    <div>
      <PageHeader
        eyebrow="Accounts"
        title="Accounts"
        description="Addresses that have declared at least one cryptographic capability. Read their active scheme, key version and declared set."
        actions={
          <Badge variant="outline">{rows.length} of {subjects.total}</Badge>
        }
      />

      <div className="container py-8">
        {!isConfigured ? (
          <NotDeployed />
        ) : (
          <>
            <div className="relative max-w-md">
              <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-white/30" />
              <Input
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search by address"
                className="pl-9"
              />
            </div>

            {subjects.isError && (
              <div className="mt-6">
                <ErrorNote error={subjects.error} title="Could not read subjects" />
              </div>
            )}

            <div className="mt-6 overflow-hidden rounded-lg border border-line bg-surface">
              <div className="hidden grid-cols-[1.6fr_1.4fr_80px_90px_100px] gap-4 border-b border-line px-4 py-3 sm:grid">
                <span className="label-eyebrow">Address</span>
                <span className="label-eyebrow">Active scheme</span>
                <span className="label-eyebrow">Key ver.</span>
                <span className="label-eyebrow">Declared</span>
                <span className="label-eyebrow text-right">Updated</span>
              </div>

              {subjects.isLoading ? (
                <div className="space-y-3 p-4">
                  {[...Array(6)].map((_, i) => (
                    <Skeleton key={i} className="h-10 w-full" />
                  ))}
                </div>
              ) : rows.length === 0 ? (
                <EmptyState compact title={query ? "No matches" : "No accounts registered yet"}>
                  {query
                    ? "Try a different address fragment."
                    : "Accounts appear here once they declare a capability."}
                </EmptyState>
              ) : (
                <ul className="divide-y divide-line/60">
                  {rows.map((row) => {
                    const scheme = schemes.byId.get(row.activeScheme);
                    return (
                      <li
                        key={row.address}
                        className="grid grid-cols-1 gap-2 px-4 py-3 sm:grid-cols-[1.6fr_1.4fr_80px_90px_100px] sm:items-center sm:gap-4"
                      >
                        <Link
                          href={`/accounts/${row.address}`}
                          className="mono text-[13px] text-white/85 transition-colors hover:text-mint"
                        >
                          {shortAddress(row.address)}
                        </Link>
                        <div className="min-w-0">
                          {scheme ? (
                            <SchemeBadge scheme={scheme} active />
                          ) : (
                            <span className="text-[12px] text-white/35">—</span>
                          )}
                        </div>
                        <span className="mono text-[12px] text-white/60">v{row.keyVersion}</span>
                        <span className="mono text-[12px] text-white/60">{row.declarations}</span>
                        <span className="text-right text-[11px] text-white/35">
                          {row.updatedAt ? new Date(row.updatedAt * 1000).toLocaleDateString() : "—"}
                        </span>
                      </li>
                    );
                  })}
                </ul>
              )}
            </div>
          </>
        )}
      </div>
    </div>
  );
}
