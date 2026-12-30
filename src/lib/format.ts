import { money } from "@/lib/money";
import { DRAFT_STATUS, LINE_STATUS, MONTHS, PERIOD, ROLES, STATES, SUBTYPES, VAT_FEATURES, type AuditEvent } from "@/lib/schemas";

const time = new Intl.DateTimeFormat("en-GB", { timeZone: "Europe/London", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });
export const ukTime = (v: string) => time.format(new Date(v));

/** 2026-12-28 as 28/12/2026. Dates have no time, so they are never converted. */
export const ukDate = (v: string) => v.slice(0, 10).split("-").reverse().join("/");
/** Today in the UK, as 2026-12-28. */
export const today = () => new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/London" }).format(new Date());

const ACTIONS: Record<string, string> = {
  create_organisation: "Created the organisation", create_company: "Created the company", update_company: "Changed company settings", invite_member: "Invited someone", revoke_invitation: "Cancelled an invitation",
  accept_invitation: "Accepted an invitation", change_member_role: "Changed a role", remove_member: "Removed access",
  add_starter_accounts: "Added the starter chart of accounts", create_account: "Added an account", update_account: "Changed an account", delete_account: "Deleted an account", set_period_status: "Changed a period", save_journal_draft: "Saved a journal", approve_journal_draft: "Approved a journal", reject_journal_draft: "Rejected a journal", withdraw_journal_draft: "Took a journal back", delete_journal_draft: "Deleted a draft journal", reverse_journal: "Reversed a journal", set_journal_approval_limit: "Changed the approval limit",
  save_contact: "Saved a contact", delete_contact: "Deleted a contact", save_document: "Saved a document", approve_document: "Approved a document", reject_document: "Rejected a document", withdraw_document: "Took a document back", delete_document: "Deleted a draft", void_document: "Voided a document", set_document_approval_limit: "Changed the approval limit",
  record_payment: "Recorded a payment", allocate: "Allocated", remove_allocation: "Removed an allocation", record_refund: "Recorded a refund", write_off: "Wrote off an invoice", reverse_payment: "Reversed a payment", save_opening_item: "Entered an opening item",
  save_payment_term: "Saved a payment term", save_payment_method: "Saved a payment method", set_payment_details: "Changed how customers pay", save_item: "Saved a product or service", import_accounts: "Imported accounts", import_items: "Imported products and services", add_attachment: "Attached a file", remove_attachment: "Removed a file",
  create_vat_return: "Started a VAT return", delete_vat_return: "Deleted a VAT return", prepare_vat_return: "Prepared a VAT return", reopen_vat_return: "Reopened a VAT return", approve_vat_return: "Approved a VAT return", record_vat_filing: "Recorded a VAT filing", add_vat_adjustment: "Added a VAT adjustment", undo_vat_adjustment: "Undid a VAT adjustment",
  save_quote: "Saved a quote", set_quote_status: "Changed a quote's status", quote_to_invoice: "Made an invoice from a quote", delete_quote: "Deleted a quote", save_repeat: "Saved a repeating entry", run_repeats: "Made repeating drafts", skip_repeat: "Skipped a repeating date", set_repeat_status: "Paused, started or ended a repeating entry", delete_repeat: "Deleted a repeating entry", save_bank_rule: "Saved a bank rule", move_bank_rule: "Moved a bank rule", delete_bank_rule: "Deleted a bank rule", apply_bank_rules: "Applied bank rules",
  create_test_company: "Made a test company", create_api_key: "Made an API key", replace_api_key: "Replaced an API key", stop_api_key: "Stopped an API key", set_api_licence: "Changed the API licence", end_api_licence: "Ended the API licence", import_contacts: "Imported customers or suppliers", import_opening_items: "Imported unpaid invoices or bills", import_opening_balances: "Imported opening balances",
  start_email: "Emailed a customer", finish_email: "Recorded whether an email was sent",
  set_bank_details: "Changed bank details", save_bank_opening_item: "Added an item brought forward", delete_bank_opening_item: "Deleted an item brought forward", import_bank_statement: "Imported a bank statement", remove_bank_import: "Removed a bank statement", match_bank_lines: "Matched a bank line", pay_from_bank: "Recorded a payment from the bank", code_bank_line: "Coded a bank line", record_transfer: "Recorded a transfer", transfer_from_bank: "Recorded a transfer from the bank", undo_bank_match: "Undid a bank match", exclude_bank_lines: "Excluded a bank line", restore_bank_line: "Put a bank line back", finish_reconciliation: "Reconciled a bank account", undo_reconciliation: "Undid a reconciliation",
};
export const actionName = (e: Pick<AuditEvent, "action">) => ACTIONS[e.action] ?? (e.action.startsWith("direct_") ? "Changed outside the app" : e.action.replaceAll("_", " "));

const FIELDS: Record<string, string> = { name: "Name", address: "Address", email: "Email", vat_registered: "VAT registered", vat_number: "VAT number", vat_features: "VAT options", year_start_month: "Year start month", year_start_day: "Year start day", separate_approver: "Separate approver", role: "Role", expires_at: "Expires", accepted_at: "Accepted", revoked_at: "Cancelled", accounts: "Accounts added", code: "Code", to_email: "Sent to", subtype: "Type", is_active: "Active", status: "Status", journal_date: "Date", total: "Total", journal_approval_limit: "Journal approval needed from", document_approval_limit: "Document approval needed from", phone: "Phone", delivery_address: "Delivery address", terms_days: "Payment terms (days)", credit_limit: "Credit limit", is_customer: "Customer", is_supplier: "Supplier", doc_date: "Date", due_date: "Due", reference: "Reference", payment_date: "Date", amount: "Amount", allocated_on: "From", removed_on: "Removed from", reversed_on: "Reversed on", void_date: "Void from", bank_last4: "Last four digits", line_count: "Lines", first_date: "First date", last_date: "Last date", item_date: "Date", exclude_reason: "Why", statement_date: "Statement date", statement_balance: "Statement balance", ledger_balance: "Books", outstanding: "Outstanding", over_limit: "Credit limit exceeded", trade_debtors: "Trade debtors to enter", trade_creditors: "Trade creditors to enter", payment_details: "Payment details", file_name: "File", days: "Days", items: "Products and services", start_date: "From", end_date: "To", box1: "Box 1", box4: "Box 4", box5: "Box 5", box6: "Box 6", box7: "Box 7", filed_on: "Filed on", filing_reference: "HMRC reference", box: "Box", tax_date: "Date", error_period: "Period of the error", discovered_on: "Found on", quote_date: "Date", expires_on: "Valid until", decision_note: "Answer", every: "Every", unit: "Unit", month_end: "Last day of the month", next_date: "Next date", run_date: "Date", skipped: "Skipped", reverse_on: "Reverses on", reverse_next_month: "Reverses next month", match_text: "Words", min_amount: "From amount", max_amount: "To amount", vat_code: "VAT", on_import: "Runs after an import", position: "Order" };
function show(k: string, v: unknown): string {
  if (v === null || v === undefined || v === "") return "None";
  if (typeof v === "boolean") return v ? "Yes" : "No";
  if (Array.isArray(v)) return v.map((x) => VAT_FEATURES[x as keyof typeof VAT_FEATURES] ?? String(x)).join(", ") || "None";
  if (["total", "amount", "statement_balance", "ledger_balance", "outstanding", "credit_limit", "document_approval_limit", "journal_approval_limit", "trade_debtors", "trade_creditors", "min_amount", "max_amount", "box1", "box4", "box5", "box6", "box7"].includes(k)) return money(Number(v));
  if (k === "status") return STATES[String(v)]?.[0] ?? (LINE_STATUS as Record<string, readonly string[]>)[String(v)]?.[0] ?? (DRAFT_STATUS as Record<string, string>)[String(v)] ?? (PERIOD as Record<string, string>)[String(v)] ?? String(v);
  if (k === "subtype") return SUBTYPES[v as keyof typeof SUBTYPES] ?? String(v);
  if (k.endsWith("_date") || ["allocated_on", "removed_on", "reversed_on", "expires_on", "reverse_on", "filed_on", "discovered_on"].includes(k)) return ukDate(String(v));
  if (k === "role") return ROLES[v as keyof typeof ROLES] ?? String(v);
  if (k === "year_start_month") return MONTHS[Number(v) - 1] ?? String(v);
  return k.endsWith("_at") ? ukTime(String(v)) : String(v);
}
/** The fields worth reading, as "Role: Bookkeeper → Read-only". Internal ids are left out. */
export function changes(e: Pick<AuditEvent, "old_values" | "new_values">): string[] {
  const o = e.old_values ?? {}, n = e.new_values ?? {};
  return Object.keys(FIELDS).filter((k) => k in o || k in n).map((k) => {
    if (e.old_values && e.new_values) return `${FIELDS[k]}: ${show(k, o[k])} → ${show(k, n[k])}`;
    const v = e.new_values ? n[k] : o[k]; return v === null || (Array.isArray(v) && !v.length) ? "" : `${FIELDS[k]}: ${show(k, v)}`;
  }).filter(Boolean);
}
