import type { ReactNode } from "react";

/** A template is made again for each page, so each new page arrives with the same small movement. */
export default function Arrive({ children }: { children: ReactNode }) { return <div className="page-in">{children}</div>; }
