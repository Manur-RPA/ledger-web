import type { Metadata } from "next";
import { Legal, type Clause } from "@/components/site";
import { APP_NAME } from "@/lib/config";

export const metadata: Metadata = { title: "Cookies" };
const C: Clause[] = [
  ["Cookies that keep you signed in", ["When you sign in, we set cookies whose names start with “sb-”. They hold your login and nothing else. Scripts on the page can't read them, and they go when you sign out. The app can't work without them."]],
  ["Small notes kept in your browser", [["Which groups in the menu you have folded away. This stays until you clear it.", "The code from an invitation link, while you sign in. This goes when you close the tab."], "These never leave your device, except the invitation code, which is sent once when you accept."]],
  ["What we don't use", ["No advertising, analytics or tracking cookies, and nothing from social networks. That is why you don't see a cookie banner: UK rules don't ask for one when every cookie is needed for the service you asked for.", "If we ever want to add another kind, we will ask you first."]],
];
export default function Cookies() { return <Legal title="Cookies" intro={`${APP_NAME} uses as few as it can.`} clauses={C} />; }
