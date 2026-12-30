import "@fontsource-variable/ibm-plex-sans/index.css";
import "@fontsource-variable/figtree/index.css";
import type { Metadata } from "next";
import { connection } from "next/server";
import type { ReactNode } from "react";
import { APP_NAME } from "@/lib/config";
import "./globals.css";

export const metadata: Metadata = { title: { default: APP_NAME, template: `%s | ${APP_NAME}` }, robots: { index: false, follow: false } };
export default async function RootLayout({ children }: { children: ReactNode }) {
  await connection(); // Every page is made per request, because the security policy changes each time.
  return <html lang="en-GB"><body>{children}</body></html>;
}
