export function PageHeader({ eyebrow, title, description, actions, children }) {
  return (
    <div className="border-b border-line/70">
      <div className="container pb-10 pt-12 sm:pt-14">
        <div className="flex flex-col gap-6 md:flex-row md:items-end md:justify-between">
          <div className="max-w-2xl">
            {eyebrow && <p className="label-eyebrow">{eyebrow}</p>}
            <h1 className="mt-3 text-3xl font-medium tracking-[-0.02em] text-white sm:text-[2.5rem] sm:leading-[1.1]">
              {title}
            </h1>
            {description && (
              <p className="mt-4 max-w-xl text-[15px] leading-relaxed text-white/55">{description}</p>
            )}
          </div>
          {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
        </div>
        {children}
      </div>
    </div>
  );
}
