import { useId, type ComponentProps, type ReactNode } from "react";
import { cn } from "@/lib/cn";

const box = "field mt-1 block w-full min-h-[38px] rounded-[5px] border border-line bg-bg px-2.5 py-1.5 text-[15px] text-ink max-sm:min-h-11 max-sm:text-base";
/** The hint sits outside the label, so screen readers give the name first and the hint after it. */
const Label = ({ label, hint, id, children, className }: { label: string; hint?: string; id: string; children: ReactNode; className?: string }) => (
  <div className={cn("text-sm text-soft", className)}><label className="block">{label}{children}</label>{hint && <span id={id} className="mt-1 block">{hint}</span>}</div>
);
type Extra = { label: string; hint?: string; wrap?: string };
export function Input({ label, hint, wrap, className, ...p }: ComponentProps<"input"> & Extra) { const id = useId(); return <Label label={label} hint={hint} id={id} className={wrap}><input aria-describedby={hint ? id : undefined} className={cn(box, className)} {...p} /></Label>; }
export function Textarea({ label, hint, wrap, className, ...p }: ComponentProps<"textarea"> & Extra) { const id = useId(); return <Label label={label} hint={hint} id={id} className={wrap}><textarea aria-describedby={hint ? id : undefined} className={cn(box, "min-h-20", className)} {...p} /></Label>; }
export function Select({ label, hint, wrap, options, className, ...p }: ComponentProps<"select"> & Extra & { options: [string, string][] }) { const id = useId(); return <Label label={label} hint={hint} id={id} className={wrap}><select aria-describedby={hint ? id : undefined} className={cn(box, className)} {...p}>{options.map(([v, t]) => <option key={v} value={v}>{t}</option>)}</select></Label>; }
export const Checkbox = ({ label, ...p }: ComponentProps<"input"> & { label: string }) => <label className="flex items-center gap-2.5 py-1"><input type="checkbox" className="size-[18px] flex-none accent-brand" {...p} />{label}</label>;
