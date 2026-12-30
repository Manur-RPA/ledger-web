import { Slot } from "@radix-ui/react-slot";
import { cva, type VariantProps } from "class-variance-authority";
import type { ComponentProps } from "react";
import { cn } from "@/lib/cn";

const solid = "btn min-h-[40px] rounded-full border px-4 py-1.5 max-sm:min-h-11";
const styles = cva("press inline-flex cursor-pointer items-center justify-center gap-2 whitespace-nowrap disabled:cursor-default disabled:opacity-50", {
  variants: { variant: { default: `${solid} border-brand bg-brand font-medium text-onbrand shadow-card hover:shadow-up`, next: `${solid} border-brand bg-brand font-semibold text-onbrand shadow-card hover:shadow-up`, outline: `${solid} border-line bg-bg hover:border-brand hover:text-brand`, danger: `${solid} border-line bg-bg text-bad hover:border-bad`, link: "p-0 text-brand underline underline-offset-3 hover:decoration-2" } },
  defaultVariants: { variant: "default" },
});
export function Button({ className, variant, asChild, ...p }: ComponentProps<"button"> & VariantProps<typeof styles> & { asChild?: boolean }) {
  const C = asChild ? Slot : "button";
  return <C className={cn(styles({ variant }), className)} {...p} />;
}
