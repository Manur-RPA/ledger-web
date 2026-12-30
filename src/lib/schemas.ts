import { z } from "zod";

export const ROLES = { owner: "Owner", accountant: "Accountant", bookkeeper: "Bookkeeper", readonly: "Read-only" } as const;
export type Role = keyof typeof ROLES;
export const roleSchema = z.enum(["owner", "accountant", "bookkeeper", "readonly"], "Choose a role.");

export const VAT_FEATURES = {
  cash_accounting: "Cash accounting", flat_rate: "Flat rate scheme", other_scheme: "Another special scheme", reverse_charge: "Reverse charge",
  imports: "Imports", ni_eu_goods: "Northern Ireland goods trade with the EU", exempt_sales: "Exempt sales",
} as const;
const vatFeature = z.enum(Object.keys(VAT_FEATURES) as [keyof typeof VAT_FEATURES]);

export const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
export const YEAR_STARTS: [string, string][] = [...MONTHS.map((m, i): [string, string] => [`${i + 1}-1`, `1 ${m}`]), ["4-6", "6 April"]];

const text = (label: string, max: number) => z.string().trim().min(1, `${label} is required.`).max(max, `${label} is too long (maximum ${max} characters).`);
const optional = (label: string, max: number) => z.string().trim().max(max, `${label} is too long (maximum ${max} characters).`).transform((v) => v || null);
export const emailSchema = z.string().trim().toLowerCase().pipe(z.email("Enter a valid email address."));
export const passwordSchema = z.string().min(12, "Use at least 12 characters.").max(72, "Use 72 characters or fewer.");
export const keySchema = z.uuid("Reload the page and try again.");
export const codeSchema = z.string().transform((v) => v.replace(/\s/g, "")).pipe(z.string().regex(/^\d{6}$/, "Enter the 6-digit code from your authenticator app."));
const checkbox = z.unknown().transform((v) => v === "on");

export const companySchema = z.object({
  name: text("Company name", 120),
  address: optional("Address", 500),
  email: z.union([z.literal("").transform(() => null), emailSchema]),
  vatRegistered: checkbox,
  vatNumber: z.string().optional().transform((v) => (v ?? "").toUpperCase().replace(/\s/g, "")),
  vatFeatures: z.array(vatFeature),
  yearStart: z.string().refine((v) => YEAR_STARTS.some(([k]) => k === v), "Choose when the financial year starts."),
}).superRefine((v, ctx) => {
  if (v.vatRegistered && !/^(GB)?(\d{9}|\d{12})$/.test(v.vatNumber)) ctx.addIssue({ code: "custom", path: ["vatNumber"], message: "Enter a UK VAT number: 9 or 12 digits, with or without GB." });
}).transform(({ yearStart, vatNumber, ...v }) => {
  const [month = 4, day = 1] = yearStart.split("-").map(Number);
  return { ...v, vatNumber: v.vatRegistered ? vatNumber : null, vatFeatures: v.vatRegistered ? v.vatFeatures : [], month, day };
});
export const organisationSchema = text("Organisation name", 120);
export const nameSchema = text("Your name", 120);

/* Rows read from the database. */
export const companyRow = z.object({
  id: z.uuid(), organisation_id: z.uuid(), name: z.string(), address: z.string().nullable(), email: z.string().nullable(), vat_registered: z.boolean(), vat_number: z.string().nullable(),
  vat_features: z.array(vatFeature), year_start_month: z.number(), year_start_day: z.number(), separate_approver: z.boolean(), journal_approval_limit: z.number().nullable(), document_approval_limit: z.number().nullable(), payment_details: z.string().nullable(), environment: z.enum(["live", "test"]), version: z.number(),
});
export type Company = z.infer<typeof companyRow>;
export const auditRow = z.object({
  id: z.number(), occurred_at: z.string(), actor_name: z.string(), action: z.string(), entity: z.string(), subject: z.string().nullable(),
  old_values: z.record(z.string(), z.unknown()).nullable(), new_values: z.record(z.string(), z.unknown()).nullable(), reason: z.string().nullable(),
});
export type AuditEvent = z.infer<typeof auditRow>;

/* ---------- ledger ---------- */
export const SUBTYPES = {
  fixed_asset: "Fixed asset", current_asset: "Current asset", current_liability: "Current liability", long_term_liability: "Long-term liability", equity: "Equity",
  income: "Income", other_income: "Other income", cost_of_sales: "Cost of sales", operating_expense: "Operating expense", other_expense: "Other expense",
} as const;
export type Subtype = keyof typeof SUBTYPES;
export const subtypeSchema = z.enum(Object.keys(SUBTYPES) as [Subtype], "Choose a type.");
export const TAX = { none: "None", sales: "Sales side", purchases: "Purchases side" } as const;
export const taxSchema = z.enum(["none", "sales", "purchases"]);
export const PERIOD = { open: "Open", review: "In review", locked: "Locked" } as const;
export const periodSchema = z.enum(["open", "review", "locked"]);
export const SOURCES = { manual: "Manual", opening: "Opening balances", invoice: "Invoice", sales_credit: "Credit note", bill: "Bill", supplier_credit: "Supplier credit", expense: "Expense", opening_item: "Opening item", payment: "Payment", refund: "Refund", write_off: "Write-off", allocation: "Allocation", bank: "Bank line", transfer: "Transfer", vat_adjustment: "VAT adjustment" } as const;
export const sourceSchema = z.enum(Object.keys(SOURCES) as [keyof typeof SOURCES]);
export const DRAFT_STATUS = { draft: "Draft", submitted: "Waiting for approval", rejected: "Rejected", posted: "Posted" } as const;
export const dateSchema = z.string().refine((v) => /^\d{4}-\d{2}-\d{2}$/.test(v) && !Number.isNaN(Date.parse(`${v}T00:00:00Z`)) && new Date(`${v}T00:00:00Z`).toISOString().startsWith(v), "Enter a valid date.");
export const accountRow = z.object({ id: z.uuid(), code: z.string(), name: z.string(), subtype: subtypeSchema, type: z.enum(["asset", "liability", "equity", "income", "expense"]), parent_id: z.uuid().nullable(), system_key: z.string().nullable(), is_bank: z.boolean(), is_active: z.boolean(), tax_behaviour: taxSchema });
export type Account = z.infer<typeof accountRow>;
export const ACCOUNT_COLUMNS = "id,code,name,subtype,type,parent_id,system_key,is_bank,is_active,tax_behaviour";
/** Accounts that only invoices, bills, payments or the system itself can change. */
export const CONTROLLED = ["trade_debtors", "trade_creditors", "customer_advances", "supplier_prepayments"];
export const draftLine = z.object({ account_id: z.uuid(), debit: z.number(), credit: z.number(), description: z.string().nullable() });
export const draftRow = z.object({
  id: z.uuid(), kind: z.enum(["manual", "opening", "reversal"]), status: z.enum(["draft", "submitted", "rejected", "posted"]), journal_date: z.string(), description: z.string(), lines: z.array(draftLine), total: z.number(),
  reverse_on: z.string().nullable(), reverses_id: z.uuid().nullable(), journal_id: z.uuid().nullable(), created_by: z.uuid(), updated_by: z.uuid(), submitted_by: z.uuid().nullable(), decision_reason: z.string().nullable(), version: z.number(),
});
export type Draft = z.infer<typeof draftRow>;
export const DRAFT_COLUMNS = "id,kind,status,journal_date,description,lines,total,reverse_on,reverses_id,journal_id,created_by,updated_by,submitted_by,decision_reason,version";
export const journalListRow = z.object({ id: z.uuid(), number: z.number(), journal_date: z.string(), source_type: sourceSchema, description: z.string(), total: z.number(), reverses_number: z.number().nullable(), reversed_by_number: z.number().nullable(), posted_by_name: z.string() });

/* ---------- sales and purchases ---------- */
export type DocType = "invoice" | "sales_credit" | "bill" | "supplier_credit" | "expense";
export type Side = "sales" | "purchases";
export const DOCS: Record<DocType, { slug: string; name: string; plural: string; side: Side; reference: string }> = {
  invoice: { slug: "invoices", name: "Invoice", plural: "Invoices", side: "sales", reference: "Customer's reference" }, sales_credit: { slug: "credit-notes", name: "Credit note", plural: "Credit notes", side: "sales", reference: "Customer's reference" },
  bill: { slug: "bills", name: "Bill", plural: "Bills", side: "purchases", reference: "Supplier's invoice number" }, supplier_credit: { slug: "supplier-credits", name: "Supplier credit", plural: "Supplier credits", side: "purchases", reference: "Supplier's credit note number" },
  expense: { slug: "expenses", name: "Expense", plural: "Expenses", side: "purchases", reference: "Receipt reference" },
};
export const docTypeSchema = z.enum(["invoice", "sales_credit", "bill", "supplier_credit", "expense"]);
export const docTypeOf = (slug: string) => (Object.keys(DOCS) as DocType[]).find((t) => DOCS[t].slug === slug);
export const sideSchema = z.enum(["sales", "purchases"]);
export const STATES: Record<string, [string, "info" | "good" | "bad" | "pick"]> = { draft: ["Draft", "info"], submitted: ["Waiting for approval", "pick"], rejected: ["Rejected", "bad"], approved: ["Approved", "good"], void: ["Void", "bad"], unpaid: ["Unpaid", "pick"], part_paid: ["Part paid", "pick"], overdue: ["Overdue", "bad"], paid: ["Paid", "good"], unused: ["Unused", "pick"], part_used: ["Part used", "pick"], used: ["Used", "good"], sent: ["Sent", "pick"], expired: ["Expired", "bad"], accepted: ["Accepted", "good"], declined: ["Declined", "bad"], invoiced: ["Invoiced", "good"], active: ["Active", "good"], paused: ["Paused", "pick"], ended: ["Ended", "info"], open: ["Open", "info"], prepared: ["Prepared", "pick"] };
export const PAYMENT_KINDS = { payment: "Payment", refund: "Refund", write_off: "Write-off" } as const;
export const contactRow = z.object({ id: z.uuid(), name: z.string(), is_customer: z.boolean(), is_supplier: z.boolean(), email: z.string().nullable(), phone: z.string().nullable(), address: z.string().nullable(), delivery_address: z.string().nullable(), vat_number: z.string().nullable(), terms_days: z.number(), credit_limit: z.number().nullable(), is_active: z.boolean(), version: z.number() });
export type Contact = z.infer<typeof contactRow>;
export const CONTACT_COLUMNS = Object.keys(contactRow.shape).join(",");
export const contactListRow = z.object({ id: z.uuid(), name: z.string(), email: z.string().nullable(), phone: z.string().nullable(), is_active: z.boolean(), owed: z.number(), overdue: z.number() });
export const docLine = z.object({ item_id: z.uuid().optional(), description: z.string(), quantity: z.string(), unit_price: z.number(), discount_bp: z.number(), account_id: z.uuid(), vat_code: z.string(), vat_name: z.string(), rate_bp: z.number(), net: z.number(), vat: z.number() });
const party = z.object({ payment_details: z.string().nullish(), name: z.string(), address: z.string().nullish(), email: z.string().nullish(), vat_number: z.string().nullish() });
export const documentRow = z.object({
  id: z.uuid(), type: docTypeSchema, status: z.enum(["draft", "submitted", "rejected", "approved", "void"]), number: z.string().nullable(), contact_id: z.uuid().nullable(), doc_date: z.string(), tax_point: z.string(), due_date: z.string(), posting_date: z.string(), reference: z.string().nullable(), notes: z.string().nullable(), delivery_address: z.string().nullable(),
  bank_account_id: z.uuid().nullable(), original_id: z.uuid().nullable(), includes_vat: z.boolean(), discount_bp: z.number(), vat_adjustment: z.number(), lines: z.array(docLine), net: z.number(), vat: z.number(), total: z.number(), is_opening: z.boolean(), over_limit: z.boolean(),
  snapshot: z.object({ company: party, contact: party.nullish(), original_number: z.string().nullish() }).nullable(), journal_id: z.uuid().nullable(), void_date: z.string().nullable(), void_journal_id: z.uuid().nullable(), created_by: z.uuid(), updated_by: z.uuid(), submitted_by: z.uuid().nullable(), decision_reason: z.string().nullable(), version: z.number(),
});
export type Doc = z.infer<typeof documentRow>;
export const DOCUMENT_COLUMNS = Object.keys(documentRow.shape).join(",");
export const documentListRow = z.object({ id: z.uuid(), type: docTypeSchema, number: z.string().nullable(), doc_date: z.string(), due_date: z.string(), contact_id: z.uuid().nullable(), contact_name: z.string().nullable(), reference: z.string().nullable(), total: z.number(), remaining: z.number(), state: z.string() });
export const paymentRow = z.object({ id: z.uuid(), kind: z.enum(["payment", "refund", "write_off"]), side: sideSchema, number: z.string(), contact_id: z.uuid(), bank_account_id: z.uuid().nullable(), payment_date: z.string(), amount: z.number(), reference: z.string().nullable(), is_opening: z.boolean(), journal_id: z.uuid(), reversed_on: z.string().nullable(), reversal_journal_id: z.uuid().nullable(), reversal_reason: z.string().nullable(), method_id: z.uuid().nullable() });
export const PAYMENT_COLUMNS = Object.keys(paymentRow.shape).join(",");
export const paymentListRow = z.object({ id: z.uuid(), kind: z.enum(["payment", "refund", "write_off"]), side: sideSchema, number: z.string(), payment_date: z.string(), contact_id: z.uuid(), contact_name: z.string(), reference: z.string().nullable(), amount: z.number(), remaining: z.number(), reversed_on: z.string().nullable() });
export const openItemRow = z.object({ kind: z.enum(["document", "payment"]), id: z.uuid(), side: sideSchema, type: z.string(), number: z.string(), reference: z.string().nullable(), item_date: z.string(), due_date: z.string(), total: z.number(), remaining: z.number() });
export type OpenItem = z.infer<typeof openItemRow>;
export const allocationRow = z.object({ id: z.uuid(), amount: z.number(), allocated_on: z.string(), removed_on: z.string().nullable(), other_kind: z.enum(["document", "payment"]), other_type: z.string(), other_id: z.uuid(), other_number: z.string(), can_remove: z.boolean() });
export type Allocation = z.infer<typeof allocationRow>;
export const vatCodeRow = z.object({ code: z.string(), name: z.string(), rate_bp: z.number() });
export type VatCode = z.infer<typeof vatCodeRow>;

/* ---------- banking ---------- */
export const LINE_STATUS = { review: ["To review", "pick"], matched: ["Matched", "good"], excluded: ["Excluded", "bad"] } as const;
export const bankAccountRow = z.object({ id: z.uuid(), code: z.string(), name: z.string(), last4: z.string().nullable(), is_active: z.boolean(), ledger: z.number(), waiting: z.number(), statement_date: z.string().nullable(), statement_balance: z.number().nullable(), reconciled_to: z.string().nullable() });
export type BankAccount = z.infer<typeof bankAccountRow>;
export const bankLineRow = z.object({ id: z.uuid(), line_date: z.string(), description: z.string(), amount: z.number(), status: z.enum(["review", "matched", "excluded"]), possible_duplicate: z.boolean(), exclude_reason: z.string().nullable(), match_id: z.uuid().nullable(), match_kind: z.enum(["matched", "payment", "coded", "transfer"]).nullable(), suggest_kind: z.enum(["journal", "item", "document"]).nullable(), suggest_id: z.uuid().nullable(), suggest_contact: z.uuid().nullable(), suggest_text: z.string().nullable() });
export type BankLine = z.infer<typeof bankLineRow>;
export const bankEntryRow = z.object({ kind: z.enum(["journal", "item"]), id: z.uuid(), entry_date: z.string(), amount: z.number(), description: z.string(), number: z.number().nullable(), cancelled: z.boolean() });
export type BankEntry = z.infer<typeof bankEntryRow>;
export const outstandingRow = z.object({ kind: z.enum(["journal", "item", "timing"]), id: z.uuid(), entry_date: z.string(), description: z.string(), number: z.number().nullable(), amount: z.number() });
export type Outstanding = z.infer<typeof outstandingRow>;

/* ---------- VAT returns ---------- */
export const VAT_BOXES = ["VAT due on sales and other outputs", "VAT due on goods from the EU (Northern Ireland only)", "Total VAT due", "VAT reclaimed on purchases and other inputs", "Net VAT", "Total sales, without VAT", "Total purchases, without VAT", "Goods sold to the EU (Northern Ireland only)", "Goods bought from the EU (Northern Ireland only)"] as const;
export const vatStatus = z.enum(["open", "prepared", "approved"]);
export const vatReturnRow = z.object({ id: z.uuid(), start_date: z.string(), end_date: z.string(), status: vatStatus, box1: z.number().nullable(), box2: z.number().nullable(), box3: z.number().nullable(), box4: z.number().nullable(), box5: z.number().nullable(), box6: z.number().nullable(), box7: z.number().nullable(), box8: z.number().nullable(), box9: z.number().nullable(), prepared_by: z.uuid().nullable(), prepared_at: z.string().nullable(), approved_by: z.uuid().nullable(), approved_at: z.string().nullable(), filed_on: z.string().nullable(), filing_reference: z.string().nullable(), version: z.number() });
export const VAT_RETURN_COLUMNS = Object.keys(vatReturnRow.shape).join(",");
export const vatFigures = z.object({ boxes: z.array(z.number()).length(9), to_pay: z.boolean(), corrected: z.number(), error_limit: z.number(), outside_sales: z.number(), unchanged: z.boolean(), notes: z.array(z.object({ level: z.enum(["block", "check"]), code: z.string(), message: z.string() })) });
export const vatEntryRow = z.object({ total_rows: z.number(), tax_point: z.string(), journal_id: z.uuid().nullable(), journal_number: z.number().nullable(), description: z.string(), contact: z.string().nullable(), vat_name: z.string(), side: sideSchema, net: z.number(), vat: z.number(), vat_box: z.number().nullable(), value_box: z.number().nullable() });
export const ADJUSTMENTS = { error: "Error on an earlier return", bad_debt_relief: "Bad debt relief", unpaid_bill: "Bill unpaid for six months", other: "Other VAT", reported: "Reported separately to HMRC", value: "Value only (box 6 or 7)" } as const;
export const adjustmentKind = z.enum(Object.keys(ADJUSTMENTS) as [keyof typeof ADJUSTMENTS], "Choose the type of adjustment."); export type AdjustmentKind = z.infer<typeof adjustmentKind>;
export const adjustmentRow = z.object({ id: z.uuid(), kind: adjustmentKind, box: z.number(), amount: z.number(), tax_date: z.string(), error_period: z.string().nullable(), discovered_on: z.string().nullable(), reason: z.string(), journal_id: z.uuid().nullable(), undone_at: z.string().nullable() });
export const oldDebtRow = z.object({ kind: z.enum(["bad_debt_relief", "unpaid_bill"]), document_id: z.uuid(), number: z.string(), contact: z.string(), relevant_date: z.string(), unpaid: z.number(), vat: z.number(), due: z.number() }); export type OldDebt = z.infer<typeof oldDebtRow>;
export const vatPartRow = z.object({ part: z.string(), id: z.uuid().nullable(), label: z.string(), amount: z.number() });

/* ---------- financial statements ---------- */
export const section = z.object({ rows: z.array(z.object({ id: z.uuid().nullable(), code: z.string(), name: z.string(), amount: z.number(), compare: z.number() })), total: z.number(), compare: z.number() }); export type Section = z.infer<typeof section>;
const profit = z.object({ gross: z.number(), profit: z.number() }), net = z.object({ net_current: z.number(), net_assets: z.number(), balanced: z.boolean() });
export const profitAndLoss = z.object({ income: section, cost_of_sales: section, other_income: section, operating_expense: section, other_expense: section }).extend({ headline: z.object({ now: profit, before: profit }) });
export const balanceSheet = z.object({ fixed_asset: section, current_asset: section, current_liability: section, long_term_liability: section, equity: section }).extend({ headline: z.object({ now: net, before: net }) });
export const statementRow = z.object({ row_no: z.number(), entry_date: z.string(), journal_id: z.uuid().nullable(), description: z.string(), reference: z.string().nullable(), charge: z.number(), payment: z.number(), balance: z.number() });
export const unusedRow = z.object({ kind: z.enum(["document", "payment"]), id: z.uuid(), side: sideSchema, type: z.string(), number: z.string(), contact_id: z.uuid(), contact: z.string(), item_date: z.string(), total: z.number(), remaining: z.number() });
export const checkRow = z.object({ name: z.string(), passed: z.boolean(), detail: z.string() });
export const exportRow = z.object({ journal_number: z.number(), line_no: z.number(), journal_date: z.string(), source: sourceSchema, description: z.string(), account_code: z.string(), account_name: z.string(), contact: z.string().nullable(), note: z.string().nullable(), debit: z.number(), credit: z.number(), tax_point: z.string().nullable(), vat_code: z.string().nullable(), vat_net: z.number().nullable(), vat_amount: z.number().nullable() });

/* ---------- lists and files ---------- */
export const termRow = z.object({ id: z.uuid(), name: z.string(), days: z.number(), is_default: z.boolean(), is_active: z.boolean() }); export type Term = z.infer<typeof termRow>;
export const methodRow = z.object({ id: z.uuid(), name: z.string(), is_active: z.boolean() }); export type Method = z.infer<typeof methodRow>;
export const itemRow = z.object({ id: z.uuid(), name: z.string(), code: z.string().nullable(), sales_description: z.string().nullable(), sales_price: z.number().nullable(), sales_account_id: z.uuid().nullable(), sales_vat: z.string().nullable(), purchase_description: z.string().nullable(), purchase_price: z.number().nullable(), purchase_account_id: z.uuid().nullable(), purchase_vat: z.string().nullable(), is_active: z.boolean(), version: z.number() }); export type Item = z.infer<typeof itemRow>;
export const ITEM_COLUMNS = Object.keys(itemRow.shape).join(",");
export const itemListRow = itemRow.omit({ version: true }).extend({ sales_account: z.string().nullable(), purchase_account: z.string().nullable() }); export type ItemChoice = z.infer<typeof itemListRow>;
export const attachmentRow = z.object({ id: z.uuid(), file_name: z.string(), content_type: z.string(), size: z.number(), uploaded_by: z.uuid(), uploaded_at: z.string() }); export type Attachment = z.infer<typeof attachmentRow>;
export const attachmentKind = z.enum(["document", "payment", "journal", "contact", "vat_return"]); export type AttachmentKind = z.infer<typeof attachmentKind>;
export const agesSchema = z.object({ not_due: z.number(), days_30: z.number(), days_60: z.number(), days_90: z.number(), older: z.number(), credits: z.number(), total: z.number() });
export const importResult = z.object({ added: z.number(), rows: z.array(z.object({ row: z.number(), path: z.string().optional(), name: z.string().optional(), result: z.enum(["new", "exists", "joined", "problem"]), code: z.string().optional(), account: z.string().optional(), note: z.string().optional() })) }); export type ImportResult = z.infer<typeof importResult>;

/* ---------- quotes, repeating entries and bank rules ---------- */
export const quoteRow = z.object({ id: z.uuid(), number: z.string(), status: z.enum(["draft", "sent", "accepted", "declined"]), contact_id: z.uuid(), quote_date: z.string(), expires_on: z.string(), terms_days: z.number().nullable(), reference: z.string().nullable(), notes: z.string().nullable(), delivery_address: z.string().nullable(), includes_vat: z.boolean(), discount_bp: z.number(), lines: z.array(docLine), net: z.number(), vat: z.number(), total: z.number(), snapshot: z.object({ company: party, contact: party }).nullable(), decision_note: z.string().nullable(), invoice_id: z.uuid().nullable(), version: z.number() }); export type Quote = z.infer<typeof quoteRow>;
export const QUOTE_COLUMNS = Object.keys(quoteRow.shape).join(",");
export const quoteListRow = z.object({ id: z.uuid(), number: z.string(), quote_date: z.string(), expires_on: z.string(), contact_name: z.string(), reference: z.string().nullable(), total: z.number(), state: z.string() });
export const quoteStatus = z.enum(["draft", "sent", "accepted", "declined"]);
export const REPEATS = { invoice: "Invoice", bill: "Bill", journal: "Journal" } as const; export const repeatKind = z.enum(["invoice", "bill", "journal"]); export type RepeatKind = z.infer<typeof repeatKind>;
export const repeatUnit = z.enum(["week", "month", "year"], "Choose weeks, months or years."), repeatStatus = z.enum(["active", "paused", "ended"]);
export const repeatLine = z.object({ item_id: z.uuid().optional(), description: z.string(), quantity: z.string(), unit_price: z.number(), discount_bp: z.number(), account_id: z.uuid(), vat_code: z.string() });
const timing = { every: z.number(), unit: repeatUnit, month_end: z.boolean(), next_date: z.string(), last_date: z.string().nullable(), status: repeatStatus };
export const repeatRow = z.object({ id: z.uuid(), kind: repeatKind, name: z.string(), contact_id: z.uuid().nullable(), details: z.looseObject({}), total: z.number(), ...timing, reverse_next_month: z.boolean(), version: z.number() }); export type Repeat = z.infer<typeof repeatRow>;
export const REPEAT_COLUMNS = Object.keys(repeatRow.shape).join(",");
export const repeatDocument = z.object({ terms_days: z.string().nullable(), reference: z.string().nullable(), notes: z.string().nullable(), delivery_address: z.string().nullable(), includes_vat: z.boolean(), discount_bp: z.number(), lines: z.array(repeatLine) }), repeatJournal = z.object({ description: z.string(), lines: z.array(draftLine) });
export const repeatListRow = z.object({ id: z.uuid(), kind: repeatKind, name: z.string(), contact_name: z.string().nullable(), total: z.number(), ...timing, due: z.boolean() });
export const MATCH_HOW = { contains: "contains", starts: "starts with", is: "is exactly" } as const;
export const bankRuleRow = z.object({ id: z.uuid(), name: z.string(), bank_id: z.uuid().nullable(), bank_name: z.string().nullable(), direction: z.number(), match_how: z.enum(["contains", "starts", "is"]), match_text: z.string(), min_amount: z.number().nullable(), max_amount: z.number().nullable(), account_id: z.uuid(), account_name: z.string(), vat_code: z.string(), description: z.string().nullable(), on_import: z.boolean(), is_active: z.boolean(), version: z.number(), used: z.number() }); export type BankRule = z.infer<typeof bankRuleRow>;
export const rulePreviewRow = z.object({ line_id: z.uuid(), line_date: z.string(), description: z.string(), amount: z.number(), rule_name: z.string(), account_name: z.string(), hold: z.string().nullable() });
/** "Every 2 weeks", "Every month, on the last day". */
export const everyText = (r: { every: number; unit: "week" | "month" | "year"; month_end: boolean }) => `Every ${r.every === 1 ? r.unit : `${r.every} ${r.unit}s`}${r.month_end ? ", on the last day" : ""}`;

/* ---------- email and the first page ---------- */
export const emailKind = z.enum(["invoice", "credit_note", "quote", "reminder"]); export type EmailKind = z.infer<typeof emailKind>;
export const emailRow = z.object({ id: z.uuid(), kind: emailKind, to_email: z.string(), status: z.enum(["sending", "sent", "failed"]), sent_by_name: z.string(), created_at: z.string() });
export const homeSchema = z.object({ bank_lines: z.number(), approvals: z.number(), drafts: z.number(), repeats: z.number(), quotes: z.number(), overdue: z.number(), bills: z.number(), steps: z.object({ address: z.boolean(), details: z.boolean(), customer: z.boolean(), invoice: z.boolean(), bank: z.boolean(), people: z.boolean() }) }); export type Home = z.infer<typeof homeSchema>;
/** What a file import would do, or did, row by row. */
export const bringIn = z.object({ added: z.number(), total: z.number().optional(), debit: z.number().optional(), credit: z.number().optional(), draft_id: z.uuid().optional(), rows: z.array(z.object({ row: z.number(), name: z.string(), result: z.enum(["new", "exists", "joined", "problem"]), detail: z.string().optional(), amount: z.number().optional(), note: z.string().nullish() })) });
export type BringIn = z.infer<typeof bringIn>;
export const staffRow = z.object({ id: z.uuid(), name: z.string(), organisation: z.string(), created_at: z.string(), starts_on: z.string().nullable(), ends_on: z.string().nullable(), per_minute: z.number().nullable(), per_day: z.number().nullable(), note: z.string().nullable(), active: z.boolean(), working_keys: z.number(), requests: z.number() });
export type StaffRow = z.infer<typeof staffRow>;
export const trendsSchema = z.object({ months: z.array(z.object({ month: z.string(), income: z.number(), costs: z.number() })).length(6), bank: z.array(z.object({ date: z.string(), balance: z.number() })).length(13), change: z.number() });
