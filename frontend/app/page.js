import Link from "next/link";
import {
  ArrowRight,
  ArrowLeftRight,
  CircuitBoard,
  Fingerprint,
  ScanSearch,
  ShieldAlert,
} from "lucide-react";

import { ConnectCta } from "@/components/connect-cta";
import { LandingStats } from "@/components/landing-stats";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { APP_CHAIN_NAME, appChain } from "@/lib/config";

const PROBLEMS = [
  {
    icon: Fingerprint,
    title: "Capability is invisible",
    body: "Whether an account signs with ECDSA, Ed25519 or ML-DSA lives in documentation, source code or nowhere at all. Other applications cannot read it, so they assume.",
  },
  {
    icon: ScanSearch,
    title: "Compatibility is guesswork",
    body: "Two addresses cannot ask the chain which schemes they share. Integrations hard-code assumptions that silently break the moment one side rotates a key.",
  },
  {
    icon: ArrowLeftRight,
    title: "Migration is uncontrolled",
    body: "Moving to a different scheme changes the security model and the key version. Without a policy boundary, a downgrade is one transaction away.",
  },
];

const STEPS = [
  {
    step: "01",
    title: "Declare",
    body: "An account or contract publishes the schemes it supports. The first declaration registers it, sets the active scheme and opens key version 1.",
  },
  {
    step: "02",
    title: "Read",
    body: "Anyone can look up live capabilities, the active scheme and key version, and whether two subjects share a scheme — no backend, no indexer.",
  },
  {
    step: "03",
    title: "Migrate",
    body: "A migration is requested, checked against six state bits, and evaluated on chain by a TapeOut circuit. Only an approving circuit can bump a key version.",
  },
];

export default function LandingPage() {
  return (
    <div>
      {/* ---------------------------------------------------------------- hero */}
      <section className="bg-field relative overflow-hidden border-b border-line">
        <div className="glow left-[8%] top-[-12rem] h-[26rem] w-[26rem] animate-mint-drift bg-mint/[0.055]" />
        <div className="glow right-[2%] top-[6rem] h-[22rem] w-[22rem] animate-mint-drift bg-mint/[0.035] [animation-delay:-7s]" />

        <div className="container relative py-20 sm:py-28">
          <div className="flex flex-wrap items-center gap-3">
            <Badge variant="outline" className="border-mint/20 text-mint/80">
              <span className="h-1 w-1 rounded-full bg-mint" />
              {APP_CHAIN_NAME}
            </Badge>
            <span className="mono text-[11px] uppercase tracking-[0.18em] text-white/30">
              Cryptographic capability &amp; migration registry
            </span>
          </div>

          <h1 className="mt-7 max-w-3xl text-[2.5rem] font-medium leading-[1.06] tracking-[-0.03em] text-white sm:text-[3.6rem]">
            Publish your cryptography.
            <br />
            <span className="mint-text">Migrate it under policy.</span>
          </h1>

          <p className="mt-6 max-w-xl text-[15px] leading-relaxed text-white/55 sm:text-base">
            AVAIN is a registry where accounts and contracts declare the signature schemes they
            support — and where every migration to a new scheme is authorised on chain by a
            tape-out circuit, not by an operator.
          </p>

          <div className="mt-9 flex flex-wrap items-center gap-3">
            <Button asChild size="lg">
              <Link href="/overview">
                Explore the registry
                <ArrowRight className="h-4 w-4" />
              </Link>
            </Button>
            <ConnectCta />
          </div>

          <div className="mt-14">
            <LandingStats />
          </div>
        </div>
      </section>

      {/* ------------------------------------------------------------- problem */}
      <section className="container py-20">
        <div className="max-w-2xl">
          <p className="label-eyebrow">The gap</p>
          <h2 className="mt-3 text-2xl tracking-[-0.02em] text-white sm:text-3xl">
            On-chain identity has no cryptographic shape.
          </h2>
          <p className="mt-4 text-[15px] leading-relaxed text-white/50">
            Addresses prove control of a key, but not which schemes they accept, how strong those
            schemes are, or what happens when they change. Three consequences follow.
          </p>
        </div>

        <div className="mt-10 grid gap-4 md:grid-cols-3">
          {PROBLEMS.map((item) => (
            <div
              key={item.title}
              className="group rounded-lg border border-line bg-surface p-6 transition-colors hover:border-mint/25"
            >
              <item.icon className="h-5 w-5 text-mint/70" />
              <h3 className="mt-5 text-[15px] font-medium text-white">{item.title}</h3>
              <p className="mt-2 text-[13.5px] leading-relaxed text-white/45">{item.body}</p>
            </div>
          ))}
        </div>
      </section>

      {/* ------------------------------------------------------------ solution */}
      <section className="border-y border-line bg-surface/40">
        <div className="container grid gap-12 py-20 lg:grid-cols-[1.05fr_0.95fr] lg:items-center">
          <div>
            <p className="label-eyebrow">The registry</p>
            <h2 className="mt-3 max-w-lg text-2xl tracking-[-0.02em] text-white sm:text-3xl">
              One canonical answer to &ldquo;what cryptography does this address accept?&rdquo;
            </h2>
            <p className="mt-4 max-w-lg text-[15px] leading-relaxed text-white/50">
              A scheme catalogue fixes the vocabulary. Capability declarations attach schemes to
              accounts and contracts, with an active scheme and a monotonic key version. Strength
              levels are read live, so a re-ranking applies to every existing declaration at once.
            </p>

            <div className="mt-8 space-y-4">
              {[
                ["Declared vs attested", "A declaration is the subject's assertion. Attestation records that an identified address made a claim — still not a proof."],
                ["Policy over precedence", "Migration requests are recorded even when refused. A denial is visible in history and can never execute."],
                ["No privileged bypass", "Only the account itself can request, execute or cancel. The owner can change policy, never bypass it."],
              ].map(([title, body]) => (
                <div key={title} className="border-l border-line pl-4">
                  <p className="text-[13.5px] font-medium text-white/85">{title}</p>
                  <p className="mt-1 text-[13px] leading-relaxed text-white/40">{body}</p>
                </div>
              ))}
            </div>
          </div>

          {/* Documentation of the circuit, not fabricated data. */}
          <div className="rounded-lg border border-line bg-black p-5 sm:p-6">
            <div className="flex items-center justify-between">
              <p className="label-eyebrow">Policy circuit</p>
              <Badge variant="outline">6 inputs · 10 NAND</Badge>
            </div>
            <p className="mt-3 text-[13px] leading-relaxed text-white/45">
              Every migration is reduced to six facts. The circuit combines them; the contract then
              obeys the output.
            </p>
            <div className="mt-5 space-y-2">
              {[
                "Target scheme is active",
                "Pair policy permits this direction",
                "Is a downgrade",
                "Downgrades authorised for this pair",
                "Source capability still declared",
                "Request is fresh (key version, source, expiry)",
              ].map((bit, i) => (
                <div
                  key={bit}
                  className="flex items-center gap-3 rounded-md border border-line/70 bg-surface px-3 py-2"
                >
                  <span className="mono text-[10px] text-white/25">b{i}</span>
                  <span className="text-[12.5px] text-white/70">{bit}</span>
                </div>
              ))}
            </div>
            <p className="mono mt-4 break-words rounded-md border border-mint/15 bg-mint/[0.03] px-3 py-2.5 text-[11px] leading-relaxed text-mint/70">
              allow = target ∧ permitted ∧ source ∧ fresh ∧ (¬downgrade ∨ authorised)
            </p>
          </div>
        </div>
      </section>

      {/* --------------------------------------------------------------- steps */}
      <section className="container py-20">
        <div className="flex flex-wrap items-end justify-between gap-4">
          <div className="max-w-xl">
            <p className="label-eyebrow">How it works</p>
            <h2 className="mt-3 text-2xl tracking-[-0.02em] text-white sm:text-3xl">
              Three moves, all on chain.
            </h2>
          </div>
          <Link
            href="/migration"
            className="group inline-flex items-center gap-2 text-sm text-white/50 transition-colors hover:text-mint"
          >
            See a live policy decision
            <ArrowRight className="h-4 w-4 transition-transform group-hover:translate-x-0.5" />
          </Link>
        </div>

        <div className="mt-10 grid gap-px overflow-hidden rounded-lg border border-line bg-line md:grid-cols-3">
          {STEPS.map((item) => (
            <div key={item.step} className="bg-surface p-6">
              <span className="mono text-[11px] text-mint/60">{item.step}</span>
              <h3 className="mt-4 text-[15px] font-medium text-white">{item.title}</h3>
              <p className="mt-2 text-[13.5px] leading-relaxed text-white/45">{item.body}</p>
            </div>
          ))}
        </div>
      </section>

      {/* ------------------------------------------------------- what it proves */}
      <section className="border-t border-line">
        <div className="container py-16">
          <div className="flex flex-col gap-6 rounded-lg border border-line bg-surface p-6 sm:p-8 md:flex-row md:items-start md:gap-10">
            <div className="flex items-center gap-3 md:w-64 md:shrink-0">
              <ShieldAlert className="h-5 w-5 text-mint" />
              <p className="text-[13.5px] font-medium leading-relaxed text-white">
                A declaration is not a security guarantee.
              </p>
            </div>
            <p className="max-w-2xl text-[13.5px] leading-relaxed text-white/45">
              Registering a scheme proves that an address made a statement, nothing more. AVAIN does
              not verify keys, implementations or custody, and the circuit does not prove the six
              inputs are true — the contracts compute them from registry state. What is verified on
              chain is the policy decision itself: a 10-gate netlist, pinned by digest, whose output
              the registry obeys.
            </p>
            <div className="md:ml-auto">
              <a
                href={appChain.blockExplorers?.default?.url}
                target="_blank"
                rel="noreferrer"
                className="inline-flex items-center gap-1.5 text-[12px] text-white/40 transition-colors hover:text-mint"
              >
                <CircuitBoard className="h-3.5 w-3.5" />
                {APP_CHAIN_NAME} explorer
              </a>
            </div>
          </div>
        </div>
      </section>

      {/* ----------------------------------------------------------------- cta */}
      <section className="container pb-24">
        <div className="bg-field relative overflow-hidden rounded-lg border border-line px-6 py-14 text-center sm:px-10">
          <div className="glow left-1/2 top-0 h-[18rem] w-[30rem] -translate-x-1/2 bg-mint/[0.06]" />
          <h2 className="mx-auto max-w-xl text-2xl tracking-[-0.02em] text-white sm:text-3xl">
            Check any account against any contract.
          </h2>
          <p className="mx-auto mt-3 max-w-lg text-[14px] leading-relaxed text-white/45">
            No wallet needed to read. Connect only when you want to declare a capability or move a
            scheme.
          </p>
          <div className="mt-8 flex flex-wrap items-center justify-center gap-3">
            <Button asChild size="lg">
              <Link href="/compatibility">
                Run a compatibility check
                <ArrowRight className="h-4 w-4" />
              </Link>
            </Button>
            <Button asChild variant="ghost" size="lg">
              <Link href="/activity">View recent activity</Link>
            </Button>
          </div>
        </div>
      </section>
    </div>
  );
}
