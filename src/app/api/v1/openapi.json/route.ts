import { openApi } from "@/lib/api/spec";
import { APP_NAME } from "@/lib/config";
import { env } from "@/lib/env";

export const dynamic = "force-dynamic";
/** The description that Power Automate, Postman and others import. It holds nothing private, so it needs no key. */
export const GET = () => Response.json(openApi(env().site, APP_NAME), { headers: { "content-disposition": 'inline; filename="openapi.json"' } });
