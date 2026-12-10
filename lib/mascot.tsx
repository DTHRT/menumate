export type Mood = "happy" | "think" | "warn";

export function Mandu({ mood = "happy", size = 32, className = "" }: { mood?: Mood; size?: number; className?: string }) {
  return (
    <svg viewBox="0 0 64 64" width={size} height={size} className={className} role="img" aria-label={`Mandu the dumpling (${mood})`}>
      <path d="M6 42c0-15 12-28 26-28s26 13 26 28c0 7-6 10-26 10S6 49 6 42z" fill="#FFF4DE" stroke="#E8B96A" strokeWidth="2.5" />
      <path d="M18 20c2 4 3 7 3 10M26 15c1 4 1 8 0 12M38 15c-1 4-1 8 0 12M46 20c-2 4-3 7-3 10" stroke="#E8B96A" strokeWidth="2" strokeLinecap="round" fill="none" />
      <ellipse cx="17" cy="41" rx="4" ry="2.6" fill="#FFB4A2" opacity={mood === "warn" ? 0.3 : 0.8} />
      <ellipse cx="47" cy="41" rx="4" ry="2.6" fill="#FFB4A2" opacity={mood === "warn" ? 0.3 : 0.8} />
      {mood === "happy" && (
        <g stroke="#3B2A1A" strokeWidth="2.5" strokeLinecap="round" fill="none">
          <path d="M20 36q3-4 6 0M38 36q3-4 6 0" />
          <path d="M26 42q6 6 12 0" fill="#C2410C" stroke="#3B2A1A" strokeLinejoin="round" />
        </g>
      )}
      {mood === "think" && (
        <g fill="#3B2A1A">
          <circle cx="24" cy="34" r="2.6" /><circle cx="42" cy="34" r="2.6" />
          <circle cx="25" cy="33" r="0.9" fill="#fff" /><circle cx="43" cy="33" r="0.9" fill="#fff" />
          <ellipse cx="33" cy="43" rx="2.4" ry="2" />
          <circle cx="56" cy="14" r="2" fill="#FDBA74" /><circle cx="60" cy="7" r="2.6" fill="#FDBA74" />
        </g>
      )}
      {mood === "warn" && (
        <g stroke="#3B2A1A" strokeWidth="2.5" strokeLinecap="round" fill="none">
          <path d="M19 30l6 2M45 30l-6 2" />
          <circle cx="23" cy="36" r="2.2" fill="#3B2A1A" stroke="none" /><circle cx="41" cy="36" r="2.2" fill="#3B2A1A" stroke="none" />
          <path d="M25 45q3.5-3 7 0t7 0" />
          <path d="M51 22q3 5 0 7q-3-2 0-7z" fill="#7DD3FC" stroke="#38BDF8" strokeWidth="1" />
        </g>
      )}
    </svg>
  );
}
