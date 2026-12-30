"use client";
import { useState } from "react";
import { Button } from "@/components/ui/button";

export function Copy({ text, children }: { text: string; children: string }) {
  const [done, setDone] = useState(false);
  return <Button type="button" variant="outline" onClick={() => navigator.clipboard.writeText(text).then(() => { setDone(true); setTimeout(() => setDone(false), 1800); }, () => setDone(false))}>{done ? "Copied" : children}</Button>;
}
