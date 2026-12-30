"use client";
import { useEffect, useRef } from "react";

/** On a slow connection a person can choose a file before the page is ready to notice. This looks once, when it is. */
export function useEarlyFile(notice: (files: FileList) => void) {
  const input = useRef<HTMLInputElement>(null), then = useRef(notice);
  useEffect(() => { const f = input.current?.files; if (f?.length) then.current(f); }, []);
  return input;
}
