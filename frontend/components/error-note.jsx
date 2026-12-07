import { AlertTriangle } from "lucide-react";

import { describeError } from "@/lib/errors";

/** Errors are white-on-charcoal with a mint rule — no red anywhere in the UI. */
export function ErrorNote({ error, title = "Something went wrong" }) {
  if (!error) return null;
  return (
    <div className="flex items-start gap-3 rounded-md border border-line bg-surface-2 px-4 py-3">
      <AlertTriangle className="mt-0.5 h-4 w-4 shrink-0 text-mint" />
      <div className="text-sm">
        <p className="font-medium text-white">{title}</p>
        <p className="mt-0.5 break-words leading-relaxed text-white/60">{describeError(error)}</p>
      </div>
    </div>
  );
}
