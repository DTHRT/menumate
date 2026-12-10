export function Peppers({ n }: { n: number }) {
  const v = Math.max(0, Math.min(3, Math.round(n || 0)));
  if (v === 0) return <span className="text-xs text-stone-400">not spicy</span>;
  return <span aria-label={`spice ${v} of 3`}>{"🌶️".repeat(v)}</span>;
}

export function Spinner({ label }: { label?: string }) {
  return (
    <div className="flex flex-col items-center gap-3 py-10 text-stone-600">
      <div className="h-10 w-10 animate-spin rounded-full border-4 border-orange-200 border-t-orange-600" />
      {label && <p className="text-sm">{label}</p>}
    </div>
  );
}
