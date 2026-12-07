"use client";

import { useState } from "react";
import { ChevronDown } from "lucide-react";

import { Badge } from "@/components/ui/badge";
import { POLICY_BITS } from "@/lib/contracts";
import { formatBytes1, inputsToBits } from "@/lib/format";
import { cn } from "@/lib/utils";

/**
 * The six inputs and the circuit's own answer. The verdict shown is the byte the
 * gate decoded — this component never recomputes the policy in JavaScript.
 */
export function PolicyTrace({ satisfied, inputs, allow, circuitId, compact = false, className }) {
  const [open, setOpen] = useState(!compact);
  const bits = satisfied ? satisfied.map(Boolean) : inputsToBits(inputs);
  const downgrade = bits[2];
  const hex = inputs ? formatBytes1(inputs) : "—";

  return (
    <div className={cn("overflow-hidden rounded-lg border border-line bg-surface", className)}>
      <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-3.5">
        <div className="flex items-center gap-2.5">
          <span
            className={cn(
              "h-1.5 w-1.5 rounded-full",
              allow ? "bg-mint shadow-[0_0_8px_2px_rgba(152,255,224,0.45)]" : "bg-white/30"
            )}
          />
          <p className="text-[13px] text-white/80">
            {allow ? "Allowed by the policy circuit" : "Denied by the policy circuit"}
          </p>
        </div>
        <div className="flex items-center gap-2">
          <Badge variant={allow ? "default" : "outline"}>{allow ? "allow" : "deny"}</Badge>
          <span className="mono text-[11px] text-white/35">in {hex}</span>
          <button
            onClick={() => setOpen((v) => !v)}
            className="flex items-center gap-1 text-[11px] text-white/45 transition-colors hover:text-white"
            aria-expanded={open}
          >
            {open ? "Hide checks" : "Show checks"}
            <ChevronDown className={cn("h-3 w-3 transition-transform", open && "rotate-180")} />
          </button>
        </div>
      </div>

      {open && (
        <div className="border-t border-line/80">
          <ul className="divide-y divide-line/60">
            {POLICY_BITS.map((bit) => {
              const value = bits[bit.index];
              const conditional = bit.index === 3;
              const neutral = bit.index === 2;
              const ok = conditional ? !downgrade || value : neutral ? true : value;

              return (
                <li key={bit.key} className="flex items-start justify-between gap-4 px-4 py-2.5">
                  <div className="flex gap-3">
                    <span className="mono mt-0.5 text-[10px] text-white/25">b{bit.index}</span>
                    <div>
                      <p className="text-[12.5px] leading-5 text-white/75">{bit.label}</p>
                      <p className="text-[11px] leading-relaxed text-white/30">{bit.detail}</p>
                    </div>
                  </div>
                  <span
                    className={cn(
                      "mono shrink-0 rounded border px-1.5 py-0.5 text-[10px] leading-4",
                      ok ? "border-mint/25 text-mint" : "border-white/20 text-white/45"
                    )}
                  >
                    {conditional && !downgrade ? "n/a" : value ? "true" : "false"}
                  </span>
                </li>
              );
            })}
          </ul>
          <div className="flex flex-wrap items-center justify-between gap-2 border-t border-line/80 px-4 py-2.5 text-[11px] text-white/35">
            <span>
              Computed on chain by the TapeOut circuit{circuitId ? ` #${circuitId}` : ""}, from six
              state bits. The app only displays the result.
            </span>
            <span className="mono">{hex}</span>
          </div>
        </div>
      )}
    </div>
  );
}
