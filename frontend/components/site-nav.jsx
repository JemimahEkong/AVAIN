"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useState } from "react";
import { Menu, X } from "lucide-react";

import { WalletButton } from "@/components/wallet-button";
import { cn } from "@/lib/utils";

const LINKS = [
  { href: "/overview", label: "Overview" },
  { href: "/accounts", label: "Accounts" },
  { href: "/contracts", label: "Contracts" },
  { href: "/compatibility", label: "Compatibility" },
  { href: "/migration", label: "Migration" },
  { href: "/activity", label: "Activity" },
];

export function SiteNav() {
  const pathname = usePathname();
  const [open, setOpen] = useState(false);

  const isActive = (href) => pathname === href || pathname.startsWith(`${href}/`);

  return (
    <header className="sticky top-0 z-40 border-b border-line/80 bg-black/80 backdrop-blur-xl">
      <div className="container flex h-16 items-center justify-between gap-6">
        <Link href="/" className="group flex items-center gap-2.5" onClick={() => setOpen(false)}>
          <span className="relative flex h-7 w-7 items-center justify-center rounded-sm border border-mint/30 bg-mint/[0.06]">
            <span className="h-1.5 w-1.5 rounded-full bg-mint shadow-[0_0_10px_2px_rgba(152,255,224,0.5)]" />
          </span>
          <span className="text-[15px] font-semibold tracking-[0.18em] text-white">AVAIN</span>
        </Link>

        <nav className="hidden items-center gap-1 lg:flex">
          {LINKS.map((link) => (
            <Link
              key={link.href}
              href={link.href}
              className={cn(
                "rounded-md px-3 py-2 text-[13px] transition-colors",
                isActive(link.href) ? "text-white" : "text-white/50 hover:text-white/85"
              )}
            >
              {link.label}
              <span
                className={cn(
                  "mx-auto mt-1 block h-px w-4 transition-all",
                  isActive(link.href) ? "bg-mint" : "bg-transparent"
                )}
              />
            </Link>
          ))}
        </nav>

        <div className="flex items-center gap-2">
          <WalletButton />
          <button
            className="flex h-9 w-9 items-center justify-center rounded-md border border-line text-white/70 lg:hidden"
            onClick={() => setOpen((v) => !v)}
            aria-label="Toggle navigation"
          >
            {open ? <X className="h-4 w-4" /> : <Menu className="h-4 w-4" />}
          </button>
        </div>
      </div>

      {open && (
        <div className="border-t border-line bg-black lg:hidden">
          <nav className="container grid gap-1 py-3">
            {LINKS.map((link) => (
              <Link
                key={link.href}
                href={link.href}
                onClick={() => setOpen(false)}
                className={cn(
                  "rounded-md px-3 py-2.5 text-sm",
                  isActive(link.href) ? "bg-white/[0.05] text-mint" : "text-white/65"
                )}
              >
                {link.label}
              </Link>
            ))}
          </nav>
        </div>
      )}
    </header>
  );
}
