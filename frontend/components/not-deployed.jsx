import { APP_CHAIN_NAME } from "@/lib/config";
import { EmptyState } from "@/components/empty-state";

/** Shown whenever addresses are missing. Never replaced with demo rows. */
export function NotDeployed() {
  return (
    <EmptyState title={`The registry is not deployed on ${APP_CHAIN_NAME} in this build`}>
      <p>
        Contract addresses are read from environment configuration at build time. Without them the
        app has no chain to read, so it shows this state instead of sample data.
      </p>
      <p className="mono mt-3 text-[11px] leading-relaxed text-white/35">
        NEXT_PUBLIC_SCHEME_REGISTRY_ADDRESS · NEXT_PUBLIC_CAPABILITY_REGISTRY_ADDRESS ·
        NEXT_PUBLIC_MIGRATION_MANAGER_ADDRESS · NEXT_PUBLIC_ACTIVITY_LOG_ADDRESS ·
        NEXT_PUBLIC_POLICY_GATE_ADDRESS
      </p>
    </EmptyState>
  );
}
