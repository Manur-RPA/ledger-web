"use client";
import { useRef, useState, useTransition, type ReactNode } from "react";
import { Alert } from "@/components/ui/misc";
import type { Result } from "@/lib/errors";

type Action = (f: FormData) => Promise<Result>;
/** Sends a form and shows the outcome. It keeps the same request key until the action succeeds, so a retry can't act twice. */
export function ActionForm({ action, children, className, onDone, hidden = {} }: { action: Action; children: (busy: boolean) => ReactNode; className?: string; onDone?: (r: Extract<Result, { ok: true }>) => void; hidden?: Record<string, string> }) {
  const [result, setResult] = useState<Result | null>(null), [busy, start] = useTransition(), key = useRef<string | null>(null);
  return (
    <form className={className} onSubmit={(e) => {
      e.preventDefault(); if (busy) return;
      const f = new FormData(e.currentTarget, (e.nativeEvent as SubmitEvent).submitter); Object.entries(hidden).forEach(([k, v]) => f.set(k, v)); f.set("key", (key.current ??= crypto.randomUUID()));
      start(async () => {
        try { const r = await action(f); setResult(r); if (r?.ok) { key.current = null; onDone?.(r); } }
        catch (x) { if (typeof x === "object" && x && "digest" in x) throw x; setResult({ ok: false, error: "The connection dropped. Try again. It is safe to press the button twice." }); }
      });
    }}>
      {children(busy)}
      {result && (result.ok ? result.message && <Alert tone="good">{result.message}</Alert> : <Alert tone="bad">{result.error}</Alert>)}
    </form>
  );
}
