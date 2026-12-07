import { Inter, JetBrains_Mono } from "next/font/google";
import Link from "next/link";

import "./globals.css";
import { Providers } from "@/components/providers";
import { SiteNav } from "@/components/site-nav";
import { NetworkBanner } from "@/components/network-banner";
import { APP_CHAIN_NAME, appChain } from "@/lib/config";

const sans = Inter({ subsets: ["latin"], variable: "--font-sans", display: "swap" });
const mono = JetBrains_Mono({ subsets: ["latin"], variable: "--font-mono", display: "swap" });

export const metadata = {
  title: "AVAIN — Cryptographic Capability & Migration Registry",
  description:
    "Accounts and contracts publish the cryptographic schemes they declare. Compatibility is answered from those declarations, and migrations are authorised on chain by a TapeOut circuit.",
};

export default function RootLayout({ children }) {
  return (
    <html lang="en" className={`${sans.variable} ${mono.variable} dark`}>
      <body className="min-h-screen antialiased">
        <Providers>
          <SiteNav />
          <NetworkBanner />
          <main className="min-h-[70vh]">{children}</main>
          <footer className="mt-24 border-t border-line">
            <div className="container flex flex-col gap-6 py-10 text-sm sm:flex-row sm:items-end sm:justify-between">
              <div>
                <p className="text-[13px] font-semibold tracking-[0.18em] text-white">AVAIN</p>
                <p className="mt-2 max-w-md text-[13px] leading-relaxed text-white/45">
                  A capability registry is a declaration layer. Registering a scheme never proves
                  that a subject implements it, holds the key, or uses it securely.
                </p>
              </div>
              <div className="flex flex-wrap items-center gap-x-5 gap-y-2 text-[12px] text-white/45">
                <Link href="/overview" className="transition-colors hover:text-mint">
                  Overview
                </Link>
                <Link href="/compatibility" className="transition-colors hover:text-mint">
                  Compatibility
                </Link>
                <Link href="/migration" className="transition-colors hover:text-mint">
                  Migration
                </Link>
                <a
                  href={appChain.blockExplorers?.default?.url}
                  target="_blank"
                  rel="noreferrer"
                  className="transition-colors hover:text-mint"
                >
                  {APP_CHAIN_NAME} explorer
                </a>
              </div>
            </div>
          </footer>
        </Providers>
      </body>
    </html>
  );
}
