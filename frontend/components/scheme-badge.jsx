import { Badge } from "@/components/ui/badge";
import { cn } from "@/lib/utils";

export function SchemeBadge({ scheme, active, attested, className, showLevel = true }) {
  if (!scheme) {
    return (
      <Badge variant="outline" className={cn("text-white/40", className)}>
        Unknown scheme
      </Badge>
    );
  }

  return (
    <span className={cn("inline-flex flex-wrap items-center gap-1.5", className)}>
      <Badge variant={active ? "solid" : "outline"} className={cn(!active && "text-white/70")}>
        {scheme.name}
        {showLevel && <span className={cn("opacity-60", active ? "text-black/60" : "text-white/40")}>L{scheme.level}</span>}
      </Badge>
      {attested && <Badge variant="default">attested</Badge>}
      {!scheme.active && <Badge variant="muted">inactive</Badge>}
    </span>
  );
}
