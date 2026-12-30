import type { Metadata } from "next";
import { ContactForm } from "@/components/contact-form";
import { Lead } from "@/components/site";
import { emailReady } from "@/lib/email";
import { env } from "@/lib/env";

export const metadata: Metadata = { title: "Contact us", description: "Ask a question or report a problem." };
export default function Contact() { const { support } = env(); return <><Lead title="Contact us"><p>Ask a question, report a problem, or tell us what is missing. We reply by email.</p></Lead><div className="mx-auto max-w-6xl px-5">{support && emailReady() ? <ContactForm /> : <p className="max-w-xl border-l-4 border-marigold bg-head px-5 py-4">The contact form isn&apos;t switched on yet.{support && <> Write to <a className="text-brand underline" href={`mailto:${support}`}>{support}</a>.</>}</p>}</div></>; }
