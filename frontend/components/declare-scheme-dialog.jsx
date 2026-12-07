"use client";

import { useMemo, useState } from "react";
import { Plus } from "lucide-react";

import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { TxButton } from "@/components/tx-button";

/**
 * Declares one scheme for the connected account, or for a subject when the
 * connected wallet holds the registrar role. No other write path exists.
 */
export function DeclareSchemeDialog({ schemes = [], declaredIds = [], asRegistrar = false, onChanged, disabled, label = "Declare capability" }) {
  const [open, setOpen] = useState(false);
  const [selected, setSelected] = useState("");

  const options = useMemo(
    () => schemes.filter((s) => s.active && !declaredIds.includes(s.id)),
    [schemes, declaredIds]
  );

  return (
    <>
      <Button size="sm" variant="outline" onClick={() => setOpen(true)} disabled={disabled}>
        <Plus className="h-3.5 w-3.5" />
        {label}
      </Button>

      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Declare a capability</DialogTitle>
            <DialogDescription>
              A declaration states that the subject supports a scheme. It is stored on chain and is
              not proof that the scheme is implemented or used safely.
              {asRegistrar && " You are writing this on behalf of the subject as a registrar."}
            </DialogDescription>
          </DialogHeader>

          {options.length === 0 ? (
            <p className="rounded-md border border-line bg-surface-2/50 px-4 py-6 text-center text-sm text-white/50">
              Every active scheme is already declared for this subject.
            </p>
          ) : (
            <div className="space-y-2">
              <Label htmlFor="scheme">Scheme</Label>
              <Select value={selected} onValueChange={setSelected}>
                <SelectTrigger id="scheme">
                  <SelectValue placeholder="Choose a scheme" />
                </SelectTrigger>
                <SelectContent>
                  {options.map((s) => (
                    <SelectItem key={s.id} value={s.id}>
                      {s.name} · level {s.level}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
          )}

          <div className="flex items-center justify-between gap-4">
            <p className="text-[11px] leading-relaxed text-white/35">
              Declaring does not change your active scheme once one is set.
            </p>
            {selected && (
              <TxButton
                contractName="capabilityRegistry"
                functionName={asRegistrar ? "declareFor" : "declare"}
                args={asRegistrar ? [asRegistrar, selected] : [selected]}
                successMessage="Capability declared on chain."
                onSuccess={() => {
                  onChanged?.();
                  setOpen(false);
                  setSelected("");
                }}
              >
                Sign declaration
              </TxButton>
            )}
          </div>
        </DialogContent>
      </Dialog>
    </>
  );
}
