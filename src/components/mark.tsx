import { APP_NAME } from "@/lib/config";

/** Two entries that balance, and the double line under them. */
export const Mark = ({ className = "size-8" }: { className?: string }) => <svg viewBox="0 0 28 28" className={className} aria-hidden><rect width="28" height="28" rx="9" fill="#0b7a50" /><path d="M6.5 8.5h8M13.5 13h8" stroke="#fff" strokeWidth="2.6" strokeLinecap="round" /><path d="M6.5 18.4h15M6.5 21.8h15" stroke="#7fe3b2" strokeWidth="1.8" strokeLinecap="round" /></svg>;
export const Logo = ({ className = "" }: { className?: string }) => <span className={`inline-flex items-center gap-2.5 font-head text-[18px] font-extrabold tracking-[-.02em] ${className}`}><Mark />{APP_NAME}</span>;
