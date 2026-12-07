import { cva } from "class-variance-authority";

import { cn } from "@/lib/utils";

const badgeVariants = cva(
  "inline-flex items-center gap-1.5 rounded-full border px-2.5 py-0.5 font-mono text-[11px] leading-5 tracking-wide transition-colors",
  {
    variants: {
      variant: {
        default: "border-mint/25 bg-mint/[0.08] text-mint",
        solid: "border-transparent bg-mint text-black",
        outline: "border-line bg-transparent text-white/70",
        muted: "border-transparent bg-white/[0.06] text-white/60",
        attention: "border-white/40 bg-white/[0.04] text-white",
      },
    },
    defaultVariants: { variant: "default" },
  }
);

export function Badge({ className, variant, ...props }) {
  return <span className={cn(badgeVariants({ variant }), className)} {...props} />;
}

export { badgeVariants };
