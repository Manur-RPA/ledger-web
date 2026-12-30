import type { Metadata } from "next";
import { MethodForm, PaymentDetailsForm, TermForm } from "@/components/list-forms";
import { H1, H2, Table, Tag } from "@/components/ui/misc";
import { requireCompany } from "@/lib/auth";
import { getMethods, getTerms } from "@/lib/lists";

export const metadata: Metadata = { title: "Payment options" };
export default async function PaymentOptions({ params }: { params: Promise<{ company: string }> }) {
  const { company: c, role, db } = await requireCompany((await params).company, "payment-options"), books = role === "owner" || role === "accountant", [terms, methods] = await Promise.all([getTerms(db, c.id), getMethods(db, c.id)]), off = <Tag tone="bad">Off</Tag>;
  return <><H1>Payment options</H1>{!books && <p className="text-soft">Only an owner or accountant can change these.</p>}<H2>Payment terms</H2><p className="mb-3 text-soft">These set the due date on invoices and bills. The default is used for new customers and suppliers. Changing a term doesn&apos;t change old invoices.</p>
    {books ? <div className="card grid gap-4 p-5">{terms.map((t) => <TermForm key={t.id} company={c.id} term={t} />)}<div className="border-t border-line pt-4"><TermForm key={terms.length} company={c.id} /></div></div> : <Table head={["Name", "Days", ""]}>{terms.map((t) => <tr key={t.id}><td>{t.name}</td><td>{t.days}</td><td>{t.is_default && <Tag tone="pick">Default</Tag>} {!t.is_active && off}</td></tr>)}</Table>}
    <H2>Payment methods</H2><p className="mb-3 text-soft">How a customer paid you, or how you paid a supplier.</p>{books ? <div className="card grid gap-4 p-5">{methods.map((m) => <MethodForm key={m.id} company={c.id} method={m} />)}<div className="border-t border-line pt-4"><MethodForm key={methods.length} company={c.id} /></div></div> : <Table head={["Name", ""]}>{methods.map((m) => <tr key={m.id}><td>{m.name}</td><td>{!m.is_active && off}</td></tr>)}</Table>}
    <H2>Payment details</H2>{role === "owner" ? <PaymentDetailsForm company={c.id} version={c.version} details={c.payment_details} /> : <p className="whitespace-pre-line">{c.payment_details ?? "Not given."} <span className="text-soft">Only an owner can change this.</span></p>}</>;
}
