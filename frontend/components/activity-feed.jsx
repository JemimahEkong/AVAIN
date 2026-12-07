"use client";

import Link from "next/link";

import { Address } from "@/components/address";
import { Badge } from "@/components/ui/badge";
import { ACTIVITY_KINDS } from "@/lib/contracts";
import { bytes32ToText, relativeTime } from "@/lib/format";
import { cn } from "@/lib/utils";

function schemeLabel(id, schemesById) {
  if (!id || id === "0x" + "0".repeat(64)) return null;
  return schemesById?.get(id)?.name || bytes32ToText(id);
}

/** Turns one ring-buffer entry into a sentence plus the objects it refers to. */
export function describeEntry(entry, schemesById) {
  const kind = Number(entry.kind);
  const name = ACTIVITY_KINDS[kind] || "Unknown";
  const a = schemeLabel(entry.a, schemesById);
  const b = schemeLabel(entry.b, schemesById);
  const level = entry.b ? Number(BigInt(entry.b) & 0xffffn) : 0;

  switch (kind) {
    case 0:
      return { name, title: "Scheme registered", detail: `${a} · strength level ${level}`, subject: null };
    case 1:
      return { name, title: "Scheme updated", detail: `${a} · strength level ${level}`, subject: null };
    case 2:
      return {
        name,
        title: b === "x" ? "Scheme status changed" : "Scheme status changed",
        detail: `${a} · ${entry.b && entry.b !== "0x" + "0".repeat(64) ? "enabled" : "disabled"}`,
        subject: null,
      };
    case 3:
      return { name, title: "Capability declared", detail: a, subject: entry.subject };
    case 4:
      return { name, title: "Capability revoked", detail: a, subject: entry.subject };
    case 5:
      return {
        name,
        title: "Active scheme rotated",
        detail: `${a} → ${b} · key version ${Number(entry.ref)}`,
        subject: entry.subject,
      };
    case 6:
      return {
        name,
        title: "Migration requested",
        detail: `${a} → ${b} · request #${Number(entry.ref)}`,
        subject: entry.subject,
      };
    case 7:
      return {
        name,
        title: "Migration denied",
        detail: `${a} → ${b} · refused by the policy circuit · request #${Number(entry.ref)}`,
        subject: entry.subject,
      };
    case 8:
      return {
        name,
        title: "Migration executed",
        detail: `${a} → ${b} · request #${Number(entry.ref)}`,
        subject: entry.subject,
      };
    case 9:
      return {
        name,
        title: "Migration cancelled",
        detail: `${a} → ${b} · request #${Number(entry.ref)}`,
        subject: entry.subject,
      };
    default:
      return { name, title: "Unknown event", detail: "", subject: entry.subject };
  }
}

export function ActivityFeed({ entries = [], schemesById, limit, showSubject = true, className }) {
  const rows = limit ? entries.slice(0, limit) : entries;

  return (
    <ul className={cn("divide-y divide-line/60", className)}>
      {rows.map((entry, index) => {
        const meta = describeEntry(entry, schemesById);
        const denied = Number(entry.kind) === 7;
        return (
          <li key={`${entry.timestamp}-${index}`} className="flex flex-wrap items-center gap-x-4 gap-y-2 px-4 py-3">
            <span
              className={cn(
                "h-1.5 w-1.5 shrink-0 rounded-full",
                denied ? "bg-white/40" : "bg-mint/80"
              )}
            />
            <div className="min-w-0 flex-1">
              <p className="text-[13px] leading-5 text-white/85">{meta.title}</p>
              {meta.detail && (
                <p className="mono truncate text-[11px] leading-4 text-white/40">{meta.detail}</p>
              )}
            </div>
            {showSubject && meta.subject && entry.subject !== "0x0000000000000000000000000000000000000000" && (
              <Link
                href={`/accounts/${entry.subject}`}
                className="mono text-[11px] text-white/40 transition-colors hover:text-mint"
              >
                {entry.subject.slice(0, 6)}…{entry.subject.slice(-4)}
              </Link>
            )}
            {denied && <Badge variant="outline">denied</Badge>}
            <time className="text-[11px] tabular-nums text-white/30" dateTime={new Date(Number(entry.timestamp) * 1000).toISOString()}>
              {relativeTime(entry.timestamp)}
            </time>
          </li>
        );
      })}
    </ul>
  );
}
