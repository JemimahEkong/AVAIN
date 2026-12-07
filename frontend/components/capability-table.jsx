"use client";

import { TxButton } from "@/components/tx-button";
import { Badge } from "@/components/ui/badge";
import { SchemeBadge } from "@/components/scheme-badge";

/**
 * Declarations for one subject. "Active" is registry state; "attested" means an
 * identified attestor recorded a claim, which is still not a proof.
 */
export function CapabilityTable({ declarations, schemesById, activeScheme, activeLevel, canManage, onChanged }) {
  if (!declarations?.length) {
    return (
      <p className="px-4 py-8 text-center text-sm text-white/45">
        No capabilities declared yet.
      </p>
    );
  }

  return (
    <div>
      <div className="hidden grid-cols-[1fr_72px_120px_1fr] gap-4 border-b border-line px-4 py-2.5 sm:grid">
        <span className="label-eyebrow">Scheme</span>
        <span className="label-eyebrow">Level</span>
        <span className="label-eyebrow">State</span>
        <span className="label-eyebrow text-right">Action</span>
      </div>

      <ul className="divide-y divide-line/60">
        {declarations.map((decl) => {
          const scheme = schemesById?.get(decl.id);
          const isActive = decl.id === activeScheme;
          const isDowngrade = activeLevel && scheme && scheme.level < activeLevel;

          return (
            <li
              key={decl.id}
              className="grid grid-cols-1 gap-3 px-4 py-4 sm:grid-cols-[1fr_72px_120px_1fr] sm:items-center sm:gap-4"
            >
              <div className="min-w-0">
                <SchemeBadge scheme={scheme} active={false} showLevel={false} />
                {scheme && (
                  <p className="mono mt-1 truncate text-[10px] text-white/25">{scheme.id}</p>
                )}
              </div>

              <span className="mono text-[13px] text-white/70">{scheme ? scheme.level : "—"}</span>

              <div className="flex flex-wrap gap-1.5">
                {isActive ? (
                  <Badge variant="solid">active</Badge>
                ) : (
                  <Badge variant="outline">declared</Badge>
                )}
                {decl.attested && <Badge variant="default">attested</Badge>}
              </div>

              <div className="flex flex-wrap items-center justify-start gap-2 sm:justify-end">
                {canManage && !isActive && !isDowngrade && (
                  <TxButton
                    contractName="capabilityRegistry"
                    functionName="setActiveScheme"
                    args={[decl.id]}
                    variant="outline"
                    size="sm"
                    successMessage="Active scheme rotated and key version bumped."
                    onSuccess={onChanged}
                  >
                    Rotate to
                  </TxButton>
                )}
                {canManage && !isActive && (
                  <TxButton
                    contractName="capabilityRegistry"
                    functionName="revoke"
                    args={[decl.id]}
                    variant="ghost"
                    size="sm"
                    successMessage="Declaration revoked."
                    onSuccess={onChanged}
                  >
                    Revoke
                  </TxButton>
                )}
                {isDowngrade && !isActive && (
                  <span className="text-[11px] text-white/35">downgrade — use Migration</span>
                )}
                {isActive && (
                  <span className="text-[11px] text-white/35">key version in use</span>
                )}
              </div>
            </li>
          );
        })}
      </ul>

      <p className="border-t border-line/60 px-4 py-3 text-[11px] leading-relaxed text-white/30">
        These are declarations made by the subject. AVAIN does not verify keys, implementations or
        custody. Rotating to a scheme with a lower level is blocked here on purpose — that path is a
        migration and must pass the policy circuit.
      </p>
    </div>
  );
}
