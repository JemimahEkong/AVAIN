export function EmptyState({ title, children, action, compact = false }) {
  return (
    <div
      className={
        compact
          ? "px-4 py-8 text-center"
          : "rounded-lg border border-dashed border-line px-6 py-14 text-center"
      }
    >
      <p className="text-sm font-medium text-white/80">{title}</p>
      {children && <div className="mx-auto mt-2 max-w-md text-sm leading-relaxed text-muted-foreground">{children}</div>}
      {action && <div className="mt-5 flex justify-center">{action}</div>}
    </div>
  );
}
