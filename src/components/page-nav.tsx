"use client";
import { useRouter } from "next/navigation";
import { Button } from "@/components/ui/button";

/** Back and forward on every page. With nothing to go back to, Back opens the company's first page. */
export function PageNav({ base }: { base: string }) {
  const router = useRouter();
  return <div className="mb-3 flex gap-2 print:hidden"><Button type="button" variant="outline" onClick={() => (window.history.length > 1 ? router.back() : router.push(base))}><span aria-hidden>←</span> Back</Button><Button type="button" variant="outline" onClick={() => router.forward()}>Forward <span aria-hidden>→</span></Button></div>;
}
