import type { Metadata } from "next";
import { gap, Legal, type Clause } from "@/components/site";
import { APP_NAME } from "@/lib/config";

export const metadata: Metadata = { title: "Data processing" };
const D: Clause[] = [
  ["Who does what", [`You are the controller of the personal information in your books. ${gap("name", "Company name")} is your processor. This page is part of the Terms, and applies for as long as we hold your data.`]],
  ["What is processed", [["About whom: your customers, suppliers, staff and other people you name in your books", "What: names, addresses, contact details, amounts, bank statement descriptions and the files you add", "Why: to store, calculate, show and send what you ask us to"], "Please don't put health details or other sensitive information in descriptions or files unless you must. If you do, you must have a lawful reason."]],
  ["What we promise", [["We use the data only on your instructions, which are these terms and what you do in the app.", "People who can reach it have promised to keep it private.", "We protect it as described on the Security page.", "We help you answer people who use their rights, and with your own duties under UK data protection law.", "We tell you without undue delay, and aim to within 48 hours, if we find out that your data was lost, changed or seen by someone who shouldn't have.", "When you leave, we delete it or give it back, as the Terms describe.", "We give you what you reasonably need to check that we do all this."]]],
  ["Other companies we use", ["You agree to us using the companies listed in the Privacy policy. We will tell account owners at least 30 days before we add or replace one. If you have a good reason to object, tell us, and you may leave without charge. We answer to you for what they do."]],
  ["Other countries", ["We send data outside the United Kingdom only with a safeguard that UK law accepts. [List the countries and safeguards.]"]],
];
export default function DataProcessing() { return <Legal title="Data processing" intro={`This is the agreement UK law asks for when one company handles personal information for another. It covers the people named in your ${APP_NAME} books.`} clauses={D} />; }
