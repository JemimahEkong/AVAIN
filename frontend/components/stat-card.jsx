import { Skeleton } from "@/components/ui/skeleton";
import { cn } from "@/lib/utils";

export function StatCard({ label, value, detail, loading, className, href }) {
  const body = (
    <div
      className={cn(
        "group relative overflow-hidden rounded-lg border border-line bg-surface p-5 transition-colors",
        href && "hover:border-mint/30",
        className
      )}
    >
      <div className="pointer-events-none absolute inset-x-0 -top-px h-px bg-gradient-to-r from-transparent via-mint/30 to-transparent opacity-0 transition-opacity group-hover:opacity-100" />
      <p className="label-eyebrow">{label}</p>
      {loading ? (
        <Skeleton className="mt-3 h-8 w-20" />
      ) : (
        <p className="mt-3 font-mono text-[26px] leading-none tracking-tight text-white">{value}</p>
      )}
      {detail && <p className="mt-2.5 text-[12px] leading-relaxed text-white/40">{detail}</p>}
    </div>
  );

  return href ? <a href={href}>{body}</a> : body;
}
