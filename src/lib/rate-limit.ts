/** Counts tries in a fixed window. It lives in this server's memory, so each copy of the app counts for itself. See docs/security-model.md. */
export class Limiter {
  private seen = new Map<string, { n: number; ends: number }>();
  constructor(private now: () => number = Date.now, private room = 20_000) {}
  /** Counts one try. Returns 0 if it may go ahead, or the seconds to wait. */
  hit(key: string, max: number, seconds: number): number {
    const t = this.now(), x = this.seen.get(key);
    if (!x || x.ends <= t) { if (this.seen.size >= this.room) this.tidy(t); this.seen.delete(key); this.seen.set(key, { n: 1, ends: t + seconds * 1000 }); return 0; }
    x.n += 1; return x.n > max ? Math.max(1, Math.ceil((x.ends - t) / 1000)) : 0;
  }
  clear(key: string) { this.seen.delete(key); }
  /** Drops finished windows, then the oldest tenth if there still isn't room, so a flood can't use up the memory. */
  private tidy(t: number) { for (const [k, x] of this.seen) if (x.ends <= t) this.seen.delete(k); let over = this.seen.size - this.room * 0.9; for (const k of this.seen.keys()) { if (over-- <= 0) break; this.seen.delete(k); } }
}
/** Each proxy in front of the app adds the address it saw to the end of this header. Only those entries can be trusted: anyone can write the ones before. */
export function clientIp(forwarded: string | null, proxies: number): string { const all = (forwarded ?? "").split(",").map((x) => x.trim()).filter(Boolean); return all.at(-Math.max(1, proxies)) ?? all[0] ?? "unknown"; }
