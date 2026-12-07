"use client";

import { useEffect, useMemo, useState } from "react";
import { useAccount } from "wagmi";
import { ArrowRight, Check, X } from "lucide-react";

import { Address } from "@/components/address";
import { EmptyState } from "@/components/empty-state";
import { ErrorNote } from "@/components/error-note";
import { NotDeployed } from "@/components/not-deployed";
import { PageHeader } from "@/components/page-header";
import { PolicyTrace } from "@/components/policy-trace";
import { TxButton } from "@/components/tx-button";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import { APP_CHAIN_NAME, isConfigured } from "@/lib/config";
import { RequestStatus } from "@/lib/contracts";
import { useAccountRequests, useMigrationPreviewForAccount, useSchemes, useSubject } from "@/lib/hooks";
import { bytes32ToText, formatTimestamp, isAddress, relativeTime, shortAddress } from "@/lib/format";

function statusBadge(status) {
  const label = RequestStatus[status] || "Unknown";
  if (status === 1) return <Badge variant="default">{label}</Badge>;
  if (status === 2) return <Badge variant="solid">{label}</Badge>;
  if (status === 4) return <Badge variant="outline">{label}</Badge>;
  return <Badge variant="muted">{label}</Badge>;
}

export default function MigrationPage() {
  const { address: connected } = useAccount();
  const [input, setInput] = useState("");
  const [account, setAccount] = useState("");

  // Seed from ?account= or the connected wallet without needing Suspense.
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const fromQuery = params.get("account");
    if (fromQuery && isAddress(fromQuery)) {
      setInput(fromQuery);
      setAccount(fromQuery);
    } else if (connected) {
      setInput((v) => v || connected);
      setAccount((v) => v || connected);
    }
  }, [connected]);

  const schemes = useSchemes();
  const subjectQuery = useSubject(account);
  const previews = useMigrationPreviewForAccount(account);
  const requests = useAccountRequests(account);

  const isSelf = connected && account && connected.toLowerCase() === account.toLowerCase();
  const subject = subjectQuery.subject;
  const activeScheme = subject?.activeScheme;

  const schemeName = (id) => {
    if (!id || id === `0x${"0".repeat(64)}`) return "—";
    return schemes.byId.get(id)?.name || bytes32ToText(id);
  };

  const candidates = previews.candidates || [];
  const requestRows = requests.requests || [];

  const submitAccount = (e) => {
    e.preventDefault();
    if (isAddress(input)) setAccount(input.trim());
  };

  if (!isConfigured) {
    return <NotDeployed />;
  }

  return (
    <div>
      <PageHeader
        eyebrow={`Migration · ${APP_CHAIN_NAME}`}
        title="Migration centre"
        description="Request, evaluate, execute or cancel a scheme migration. Every decision is made by the taped-out policy circuit on chain, not by this page."
        actions={
          isSelf ? (
            <Badge variant="default">
              <Check className="h-2.5 w-2.5" /> acting as this account
            </Badge>
          ) : (
            <Badge variant="outline">read-only for this account</Badge>
          )
        }
      />

      <div className="container py-8">
        <form onSubmit={submitAccount} className="mb-8 flex flex-col gap-3 sm:flex-row sm:items-end">
          <div className="flex-1">
            <label htmlFor="account" className="label-eyebrow">
              Account address
            </label>
            <Input
              id="account"
              placeholder="0x…"
              value={input}
              onChange={(e) => setInput(e.target.value)}
              aria-label="Account address"
            />
          </div>
          <Button type="submit" variant="secondary" disabled={!isAddress(input)}>
            Load account
          </Button>
          {connected && (
            <Button type="button" variant="ghost" onClick={() => { setInput(connected); setAccount(connected); }}>
              Use connected wallet
            </Button>
          )}
        </form>

        {!account ? (
          <EmptyState title="Choose an account">
            Enter an account address, or connect a wallet, to see the schemes it can migrate to and any
            open request.
          </EmptyState>
        ) : subjectQuery.isError ? (
          <ErrorNote error={subjectQuery.error} title="Could not read this account" />
        ) : subjectQuery.isLoading ? (
          <Skeleton className="h-40 w-full" />
        ) : !subject?.registered ? (
          <EmptyState title="This account has no declared capabilities">
            <p>
              {shortAddress(account)} is not registered in the capability registry. An account must
              declare at least one scheme before it can migrate.
            </p>
          </EmptyState>
        ) : (
          <div className="space-y-10">
            {/* current state */}
            <section className="rounded-lg border border-line bg-surface p-5">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <p className="label-eyebrow">Current scheme</p>
                  <p className="mt-1 text-lg text-white">{schemeName(activeScheme)}</p>
                  <p className="mono mt-0.5 text-[11px] text-white/30">
                    <Address address={account} />
                  </p>
                </div>
                <div className="flex items-center gap-6">
                  <div className="text-right">
                    <p className="label-eyebrow">Key version</p>
                    <p className="mono mt-1 text-lg text-white">{subject.keyVersion}</p>
                  </div>
                  <div className="text-right">
                    <p className="label-eyebrow">Declarations</p>
                    <p className="mono mt-1 text-lg text-white">{subject.declarations.length}</p>
                  </div>
                </div>
              </div>
            </section>

            {/* open request */}
            {subjectQuery.openRequestId > 0 && (
              <OpenRequest
                requestId={subjectQuery.openRequestId}
                requestRows={requestRows}
                previews={requests.previews}
                schemes={schemes}
                isSelf={isSelf}
                onDone={() => { subjectQuery.refetch(); requests.refetch(); }}
              />
            )}

            {/* eligible targets */}
            <section>
              <div className="mb-3 flex items-center justify-between">
                <h2 className="text-sm font-medium text-white">Eligible target schemes</h2>
                <span className="mono text-[11px] text-white/30">{candidates.length} candidates</span>
              </div>

              {previews.isLoading ? (
                <div className="space-y-3">
                  {[...Array(2)].map((_, i) => (
                    <Skeleton key={i} className="h-24 w-full" />
                  ))}
                </div>
              ) : candidates.length === 0 ? (
                <EmptyState compact title="No other active schemes">
                  The catalogue has no other active scheme to migrate to.
                </EmptyState>
              ) : (
                <ul className="space-y-3">
                  {candidates.map((scheme) => {
                    const preview = previews.previews[scheme.id];
                    const allow = preview?.allow;
                    return (
                      <li key={scheme.id} className="rounded-lg border border-line bg-surface p-4">
                        <div className="flex flex-wrap items-center justify-between gap-3">
                          <div className="min-w-0">
                            <div className="flex items-center gap-2">
                              <ArrowRight className="h-3.5 w-3.5 text-white/30" />
                              <p className="text-[13.5px] text-white/85">{scheme.name}</p>
                              <span className="mono text-[10px] text-white/25">L{scheme.level}</span>
                            </div>
                            <p className="mono mt-1 truncate text-[10px] text-white/25">{scheme.id}</p>
                          </div>
                          <div className="flex items-center gap-2">
                            {allow === undefined ? (
                              <Badge variant="muted">unavailable</Badge>
                            ) : (
                              <Badge variant={allow ? "default" : "outline"}>
                                {allow ? "circuit allows" : "circuit denies"}
                              </Badge>
                            )}
                          </div>
                        </div>

                        {preview && (
                          <div className="mt-3">
                            <PolicyTrace
                              allowed={preview.allow}
                              allow={preview.allow}
                              inputs={preview.inputs}
                              satisfied={preview.satisfied}
                              circuitId={undefined}
                              compact
                            />
                          </div>
                        )}

                        <div className="mt-3 flex items-center justify-between gap-3">
                          <p className="text-[11px] text-white/35">
                            {isSelf
                              ? "Requesting records the circuit's decision. A denied request cannot be executed."
                              : "Only this account can submit a migration request."}
                          </p>
                          <TxButton
                            contractName="migrationManager"
                            functionName="requestMigration"
                            args={[scheme.id]}
                            disabled={!isSelf}
                            successMessage="Migration request submitted."
                            onSuccess={() => { subjectQuery.refetch(); requests.refetch(); }}
                          >
                            Request migration
                          </TxButton>
                        </div>
                      </li>
                    );
                  })}
                </ul>
              )}
            </section>

            {/* history */}
            <section>
              <div className="mb-3 flex items-center justify-between">
                <h2 className="text-sm font-medium text-white">Request history</h2>
                <span className="mono text-[11px] text-white/30">
                  scanned {requests.totalScanned} of {requests.totalRequests}
                </span>
              </div>

              {requests.isLoading ? (
                <Skeleton className="h-32 w-full" />
              ) : requests.isError ? (
                <ErrorNote error={requests.error} title="Could not read requests" />
              ) : requestRows.length === 0 ? (
                <EmptyState compact title="No migration requests yet">
                  Requests you create will be listed here with the circuit's verdict.
                </EmptyState>
              ) : (
                <ul className="divide-y divide-line/60 rounded-lg border border-line bg-surface">
                  {requestRows.map((r) => (
                    <li key={r.id} className="flex flex-wrap items-center gap-x-4 gap-y-2 px-4 py-3">
                      <span className="mono text-[11px] text-white/30">#{r.id}</span>
                      <div className="min-w-0 flex-1">
                        <p className="text-[13px] text-white/85">
                          {schemeName(r.fromScheme)} <span className="text-white/30">→</span>{" "}
                          {schemeName(r.toScheme)}
                        </p>
                        <p className="text-[11px] text-white/35">
                          requested {relativeTime(r.requestedAt)} · expires {formatTimestamp(r.expiresAt)}
                        </p>
                      </div>
                      {statusBadge(r.status)}
                    </li>
                  ))}
                </ul>
              )}
            </section>
          </div>
        )}
      </div>
    </div>
  );
}

function OpenRequest({ requestId, requestRows, previews, schemes, isSelf, onDone }) {
  const req = requestRows.find((r) => r.id === Number(requestId));
  const preview = previews[Number(requestId)];

  const schemeName = (id) => schemes.byId.get(id)?.name || bytes32ToText(id);

  return (
    <section className="rounded-lg border border-mint/25 bg-mint/[0.03] p-5">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <p className="label-eyebrow text-mint/80">Open request #{Number(requestId)}</p>
          <p className="mt-1 text-[15px] text-white">
            {req ? `${schemeName(req.fromScheme)} → ${schemeName(req.toScheme)}` : "Loading request…"}
          </p>
        </div>
        <Badge variant="default">pending</Badge>
      </div>

      {preview && (
        <div className="mt-3">
          <PolicyTrace allow={preview.allow} inputs={preview.inputs} satisfied={preview.satisfied} compact />
        </div>
      )}

      <div className="mt-4 flex flex-wrap items-center gap-3">
        <TxButton
          contractName="migrationManager"
          functionName="executeMigration"
          args={[BigInt(requestId)]}
          disabled={!isSelf}
          successMessage="Migration executed. Key version advanced."
          onSuccess={onDone}
        >
          Execute migration
        </TxButton>
        <TxButton
          contractName="migrationManager"
          functionName="cancelMigration"
          args={[BigInt(requestId)]}
          variant="outline"
          disabled={!isSelf}
          successMessage="Request cancelled."
          onSuccess={onDone}
        >
          Cancel request
        </TxButton>
        {!isSelf && (
          <span className="text-[11px] text-white/40">Connect as this account to act on the request.</span>
        )}
      </div>
    </section>
  );
}
