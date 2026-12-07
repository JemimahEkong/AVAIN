"use client";

import { useMemo } from "react";
import Link from "next/link";
import { ArrowRight, CalendarClock, KeyRound, ShieldAlert } from "lucide-react";

import { Address } from "@/components/address";
import { CapabilityTable } from "@/components/capability-table";
import { DeclareSchemeDialog } from "@/components/declare-scheme-dialog";
import { ErrorNote } from "@/components/error-note";
import { NotDeployed } from "@/components/not-deployed";
import { PageHeader } from "@/components/page-header";
import { PolicyTrace } from "@/components/policy-trace";
import { Skeleton } from "@/components/ui/skeleton";
import { TxButton } from "@/components/tx-button";
import { isConfigured } from "@/lib/config";
import { useAccount } from "wagmi";
import { useRegistrarStatus } from "@/lib/hooks";
import { useActivity, useSchemes, useSubject } from "@/lib/hooks";
import { isAddress } from "@/lib/format";

/**
 * One detail view shared by accounts and contracts. The only difference is
 * who is allowed to declare: an account declares for itself, a contract needs a
 * registrar to declare on its behalf.
 */
export function SubjectDetail({ address, mode = "account" }) {
  const { address: connected } = useAccount();
  const schemes = useSchemes();
  const { subject, declarations, openRequestId, isLoading, isError, error } = useSubject(address);
  const activity = useActivity(256);
  const registrar = useRegistrarStatus(connected);

  const isOwn = connected?.toLowerCase() === address?.toLowerCase();
  const canManage = mode === "account" ? isOwn : Boolean(registrar.data);
  const canDeclare = mode === "account" ? isOwn : Boolean(registrar.data) && Boolean(connected);
  const declaredIds = declarations.map((d) => d.id);
  const isRegistered = Boolean(subject?.registered);
  const activeLevel = subject?.activeScheme
    ? schemes.byId.get(subject.activeScheme)?.level || 0
    : 0;

  const history = useMemo(
    () =>
      (activity.data || []).filter(
        (entry) => entry.subject?.toLowerCase() === address?.toLowerCase()
      ),
    [activity.data, address]
  );

  if (!isAddress(address)) {
    return (
      <div className="container py-16">
        <p className="text-sm text-white/50">“{address}” is not a valid address.</p>
      </div>
    );
  }

  return (
    <div>
      <PageHeader
        eyebrow={`${mode === "account" ? "Account" : "Contract"} · ${address}`}
        title={mode === "account" ? "Account capabilities" : "Contract capabilities"}
        description={
          mode === "account"
            ? "Everything this address has declared, its active scheme and key version, and the migrations it can run."
            : "Schemes this contract declares support for, and the verification claims recorded about them."
        }
        actions={
          canDeclare && isConfigured ? (
            <DeclareSchemeDialog
              schemes={schemes.schemes}
              declaredIds={declaredIds}
              asRegistrar={mode === "contract" ? address : undefined}
              onChanged={() => {}}
              disabled={schemes.isLoading || !connected}
            />
          ) : undefined
        }
      />

      <div className="container py-10">
        {!isConfigured ? (
          <NotDeployed />
        ) : (
          <>
            {isError && <ErrorNote error={error} title="Could not read this subject" />}

            {isLoading && !subject ? (
              <div className="space-y-3">
                <Skeleton className="h-24 w-full" />
                <Skeleton className="h-40 w-full" />
              </div>
            ) : !isRegistered ? (
              <div className="rounded-lg border border-dashed border-line px-6 py-14 text-center">
                <p className="text-[13px] font-medium text-white/80">Not registered</p>
                <p className="mx-auto mt-2 max-w-md text-sm leading-relaxed text-muted-foreground">
                  {mode === "account"
                    ? "This address has not declared any capability yet. Declaring one registers it, sets the active scheme and opens key version 1."
                    : "This contract has no declared capabilities. A registrar can declare them on its behalf."}
                </p>
                {canDeclare && (
                  <div className="mt-5 flex justify-center">
                    <DeclareSchemeDialog
                      schemes={schemes.schemes}
                      declaredIds={[]}
                      asRegistrar={mode === "contract" ? address : undefined}
                      onChanged={() => {}}
                    />
                  </div>
                )}
              </div>
            ) : (
              <>
                {/* identity strip */}
                <div className="grid gap-4 md:grid-cols-3">
                  <div className="rounded-lg border border-line bg-surface p-5">
                    <p className="label-eyebrow">Active scheme</p>
                    {subject.activeScheme ? (
                      <>
                        <p className="mt-3 text-[15px] font-medium text-white">
                          {schemes.byId.get(subject.activeScheme)?.name || "Unknown scheme"}
                        </p>
                        <p className="mono mt-1 break-all text-[11px] text-white/30">
                          {subject.activeScheme}
                        </p>
                        <div className="mt-3 flex items-center gap-2 text-[11px] text-white/40">
                          <KeyRound className="h-3 w-3 text-mint/60" />
                          Key version {subject.keyVersion}
                        </div>
                      </>
                    ) : (
                      <p className="mt-3 text-sm text-white/40">None set</p>
                    )}
                  </div>

                  <div className="rounded-lg border border-line bg-surface p-5">
                    <p className="label-eyebrow">Declarations</p>
                    <p className="mt-3 font-mono text-[26px] leading-none text-white">
                      {subject.declarations.length}
                    </p>
                    <p className="mt-2 text-[11px] text-white/40">
                      of {16} possible per subject
                    </p>
                    {openRequestId > 0 && (
                      <div className="mt-3 rounded-md border border-mint/20 bg-mint/[0.04] px-3 py-2 text-[11px] text-mint/80">
                        Migration request #{openRequestId} is open
                      </div>
                    )}
                  </div>

                  <div className="rounded-lg border border-line bg-surface p-5">
                    <p className="label-eyebrow">Last activity</p>
                    <p className="mt-3 flex items-center gap-2 text-[13px] text-white/75">
                      <CalendarClock className="h-3.5 w-3.5 text-white/35" />
                      {subject.updatedAt ? new Date(subject.updatedAt * 1000).toLocaleString() : "—"}
                    </p>
                    <p className="mt-3 text-[11px] leading-relaxed text-white/40">
                      Subject kind:{" "}
                      <span className="mono text-white/55">
                        {subject.kind === 1 ? "account" : subject.kind === 2 ? "contract" : "unknown"}
                      </span>
                      {" · "}
                      {mode === "contract" && registrar.data
                        ? "you hold the registrar role"
                        : mode === "account" && isOwn
                        ? "you own this account"
                        : "read only"}
                    </p>
                  </div>
                </div>

                {/* capabilities */}
                <section className="mt-8 rounded-lg border border-line bg-surface">
                  <header className="flex flex-wrap items-center justify-between gap-3 border-b border-line px-4 py-3.5">
                    <div>
                      <h2 className="text-sm font-medium text-white">Declared capabilities</h2>
                      <p className="mt-0.5 text-[11px] text-white/35">
                        Level is read live from the catalogue. Attestation records a claim by an
                        identified address, not a proof.
                      </p>
                    </div>
                    {canDeclare && (
                      <DeclareSchemeDialog
                        schemes={schemes.schemes}
                        declaredIds={declaredIds}
                        asRegistrar={mode === "contract" ? address : undefined}
                        onChanged={() => {}}
                      />
                    )}
                  </header>
                  <CapabilityTable
                    declarations={declarations}
                    schemesById={schemes.byId}
                    activeScheme={subject.activeScheme}
                    activeLevel={activeLevel}
                    canManage={canManage}
                    onChanged={() => {}}
                  />
                </section>

                {/* migration shortcuts */}
                {mode === "account" && isOwn && openRequestId === 0 && subject.activeScheme && (
                  <section className="mt-8 rounded-lg border border-line bg-surface p-5">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div>
                        <h2 className="text-sm font-medium text-white">Migrate</h2>
                        <p className="mt-0.5 text-[11px] text-white/35">
                          Preview every eligible target and the circuit's six-bit decision.
                        </p>
                      </div>
                      <Link
                        href={`/migration?account=${address}`}
                        className="inline-flex items-center gap-1.5 text-[12px] text-mint transition-colors hover:text-mint/80"
                      >
                        Open migration centre
                        <ArrowRight className="h-3 w-3" />
                      </Link>
                    </div>
                  </section>
                )}

                {/* history */}
                <section className="mt-8 rounded-lg border border-line bg-surface">
                  <header className="flex items-center justify-between border-b border-line px-4 py-3.5">
                    <div>
                      <h2 className="text-sm font-medium text-white">History for this subject</h2>
                      <p className="mt-0.5 text-[11px] text-white/35">
                        Filtered from the on-chain ring buffer. The buffer holds the latest 256
                        entries only.
                      </p>
                    </div>
                    <Link
                      href="/activity"
                      className="text-[11px] text-white/40 transition-colors hover:text-mint"
                    >
                      All activity
                    </Link>
                  </header>
                  {history.length === 0 ? (
                    <p className="px-4 py-8 text-center text-sm text-white/40">
                      No recorded events for this subject in the current buffer.
                    </p>
                  ) : (
                    <ActivityFeed entries={history} schemesById={schemes.byId} showSubject={false} />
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
