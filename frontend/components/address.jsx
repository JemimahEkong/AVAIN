"use client";

import Link from "next/link";
import { ArrowUpRight } from "lucide-react";

import { explorerAddressUrl } from "@/lib/config";
import { shortAddress } from "@/lib/format";
import { cn } from "@/lib/utils";

/** Address chip: internal page when we know the kind, explorer otherwise. */
export function Address({ address, href, short = true, className, mono = true }) {
  if (!address) return <span className="text-white/30">—</span>;

  const external = explorerAddressUrl(address);
  const label = short ? shortAddress(address) : address;

  return (
    <span className={cn("inline-flex items-center gap-1.5", className)}>
      {href ? (
        <Link href={href} className={cn("transition-colors hover:text-mint", mono && "mono text-[13px]")}>
          {label}
        </Link>
      ) : (
        <span className={cn("text-white/85", mono && "mono text-[13px]")}>{label}</span>
      )}
      {external && (
        <a
          href={external}
          target="_blank"
          rel="noreferrer"
          aria-label={`View ${address} on the explorer`}
          className="text-white/25 transition-colors hover:text-mint"
        >
          <ArrowUpRight className="h-3 w-3" />
        </a>
      )}
    </span>
  );
}
