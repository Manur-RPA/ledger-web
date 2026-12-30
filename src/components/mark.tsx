import { APP_NAME } from "@/lib/config";

/** Two entries that balance, and the double line under them. */
export const Mark = ({ className = "size-7" }: { className?: string }) => <svg viewBox="0 0 28 28" className={className} aria-hidden><rect width="28" height="28" rx="6" fill="#0b6570" /><path d="M6 8h9M13 13h9" stroke="#fff" strokeWidth="2.6" /><path d="M6 18.6h16M6 22.4h16" stroke="#f4b12e" strokeWidth="1.9" /></svg>;
export const Logo = ({ className = "" }: { className?: string }) => <span className={`inline-flex items-center gap-2.5 font-head text-[17px] font-bold ${className}`} style={{ fontStretch: "108%" }}><Mark />{APP_NAME}</span>;
