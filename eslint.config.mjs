import next from "eslint-config-next/core-web-vitals";
import ts from "eslint-config-next/typescript";

const config = [
  { ignores: [".next/**", "node_modules/**", "next-env.d.ts", "tests/reference/**", "test-results/**", "playwright-report/**"] },
  ...next,
  ...ts,
  { rules: { "@typescript-eslint/no-explicit-any": "error", "no-console": ["error", { allow: ["error"] }] } },
  { files: ["tests/support/**"], rules: { "no-console": "off" } },
];
export default config;
