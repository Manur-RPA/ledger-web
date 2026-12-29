/** Accepts only a path inside this app, so a link can't send someone to another site after login. */
export function safePath(value: unknown, fallback = "/companies"): string {
  if (typeof value !== "string" || !value.startsWith("/") || /[\\\u0000-\u001f]/.test(value)) return fallback;
  try {
    const u = new URL(value, "http://app.invalid");
    return u.origin === "http://app.invalid" && !u.pathname.startsWith("//") ? u.pathname + u.search : fallback;
  } catch {
    return fallback;
  }
}
