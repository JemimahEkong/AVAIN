"use client";

import { useMemo } from "react";

import { ActivityFeed } from "@/components/activity-feed";
import { EmptyState } from "@/components/empty-state";
import { ErrorNote } from "@/components/error-note";
import { NotDeployed } from "@/components/not-deployed";
import { PageHeader } from "@/components/page-header";
import { StatCard } from "@/components/stat-card";
import { Badge } from "@/components/ui/badge";
import { Skeleton } from "@/components/ui/skeleton";
import { APP_CHAIN_NAME, isConfigured } from "@/lib/config";
import { useActivity, useSchemes } from "@/lib/hooks";

export default function ActivityPage() {
  const activity = useActivity(256);
  const schemes = useSchemes();

  const entries = activity.data || [];

  const counts = useMemo(() => {
    let declarations = 0;
    let migrations = 0;
    let denied = 0;
    for (const e of entries) {
      const k = Number(e.kind);
      if (k === 3 || k === 4) declarations += 1;
      if (k >= 6) migrations += 1;
      if (k === 7) denied += 1;
    }
    return { declarations, migrations, denied };
  }, [entries]);

  if (!isConfigured) {
    return <NotDeployed />;
  }

  return (
    <div>
      <PageHeader
        eyebrow={`Activity · ${APP_CHAIN_NAME}`}
        title="Activity"
        description="The registry's ring buffer, decoded from on-chain events only. Nothing here is fabricated or cached off chain."
        actions={
          <Badge variant="outline">
            {activity.isFetching ? "Refreshing" : `${entries.length} entries`}
          </Badge>
        }
      />

      <div className="container py-8">
        {activity.isError && (
          <div className="mb-6">
            <ErrorNote error={activity.error} title="Could not read the activity log" />
          </div>
        )}

        <div className="grid gap-4 sm:grid-cols-3">
          <StatCard
            label="Capability events"
            value={counts.declarations}
            detail="declarations and revocations"
            loading={activity.isLoading}
          />
          <StatCard
            label="Migration events"
            value={counts.migrations}
            detail="requested, denied, executed, cancelled"
            loading={activity.isLoading}
          />
          <StatCard
            label="Denied by circuit"
            value={counts.denied}
            detail="refused migration requests"
            loading={activity.isLoading}
          />
        </div>

        <section className="mt-6 overflow-hidden rounded-lg border border-line bg-surface">
          <header className="flex items-center justify-between border-b border-line px-4 py-3.5">
            <div>
              <h2 className="text-sm font-medium text-white">Event stream</h2>
              <p className="mt-0.5 text-[11px] text-white/35">
                Newest first, bounded by the on-chain ring buffer (256 entries).
              </p>
            </div>
          </header>

          {activity.isLoading ? (
            <div className="space-y-3 p-4">
              {[...Array(6)].map((_, i) => (
                <Skeleton key={i} className="h-10 w-full" />
              ))}
            </div>
          ) : entries.length === 0 ? (
            <EmptyState compact title="No events yet">
              Registrations, declarations, rotations and migrations will appear here as they are recorded on chain.
            </EmptyState>
          ) : (
            <ActivityFeed entries={entries} schemesById={schemes.byId} showSubject />
          )}
        </section>
      </div>
    </div>
  );
}
