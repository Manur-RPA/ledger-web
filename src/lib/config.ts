/** Change the product name here. The three brand colours are at the top of src/app/globals.css. */
export const APP_NAME = "Ledger App";
/** The date of the current terms and privacy policy. Change it when they change. It is stored with each new account. */
export const TERMS_VERSION = "2026-12-30";
/** Who runs the service. Fill these in before launch: the legal pages show a gap for each one that is null. */
export const OPERATOR: Record<"name" | "number" | "address" | "email" | "country" | "host" | "ico", string | null> = { name: null, number: null, address: null, email: null, country: null, host: null, ico: null };
/** Until this is true, search engines are asked to stay away and the legal pages say they are drafts. */
export const LAUNCHED: boolean = false;
export const MONTH_HINT = "Type {month} to show the month of each one, such as January 2027.";
