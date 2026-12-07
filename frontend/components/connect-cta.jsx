"use client";

import Link from "next/link";
import { useAccount } from "wagmi";
import { ArrowRight } from "lucide-react";

import { Button } from "@/components/ui/button";

export function ConnectCta({ label = "Connect wallet", className, variant = "secondary", size = "lg" }) {
  const { isConnected } = useAccount();

  if (isConnected) {
    return (
      <Button asChild variant={variant} size={size} className={className}>
        <Link href="/migration">
          Open migration centre
          <ArrowRight className="h-4 w-4" />
        </Link>
      </Button>
    );
  }

  return (
    <Button
      variant={variant}
      size={size}
      className={className}
      onClick={() => window.dispatchEvent(new Event("avain:connect"))}
    >
      {label}
      <ArrowRight className="h-4 w-4" />
    </Button>
  );
}
