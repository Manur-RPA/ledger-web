/** The shape of a page while it loads, so nothing jumps when it arrives. */
export const Bars = () => <div role="status" className="waiting"><span className="sr-only">Loading…</span><div aria-hidden className="h-8 w-52 rounded bg-head" />{[70, 100, 100, 100, 85].map((w, i) => <div key={i} aria-hidden className="mt-4 h-9 rounded bg-head" style={{ width: `${w}%` }} />)}</div>;
