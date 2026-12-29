import type { ReactNode } from "react";
import { H1 } from "@/components/ui/misc";
import { APP_NAME } from "@/lib/config";

export const AuthCard = ({ title, children }: { title: string; children: ReactNode }) => (
  <main className="mx-auto w-full max-w-[440px] px-5 py-14"><p className="mb-6 font-semibold text-brand">{APP_NAME}</p><H1>{title}</H1>{children}</main>
);
