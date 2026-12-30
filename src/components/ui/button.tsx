import { Slot } from "@radix-ui/react-slot";
import { cva, type VariantProps } from "class-variance-authority";
import type { ComponentProps } from "react";
import { cn } from "@/lib/cn";

const styles = cva("press inline-flex min-h-[38px] cursor-pointer items-center justify-center gap-2 whitespace-nowrap rounded-[5px] border px-3.5 py-1.5 disabled:cursor-default disabled:opacity-50 max-sm:min-h-11", {
  variants: { variant: { default: "border-brand bg-brand font-medium text-onbrand hover:bg-[color-mix(in_srgb,var(--brand)_88%,var(--ink))]", next: "border-marigold bg-marigold font-semibold text-aubergine hover:border-marigold-down hover:bg-marigold-down", outline: "border-line bg-bg hover:border-brand", danger: "border-line bg-bg text-bad hover:border-bad", link: "min-h-0 border-0 p-0 text-brand underline underline-offset-3 hover:decoration-2 max-sm:min-h-0" } },
  defaultVariants: { variant: "default" },
});
export function Button({ className, variant, asChild, ...p }: ComponentProps<"button"> & VariantProps<typeof styles> & { asChild?: boolean }) {
  const C = asChild ? Slot : "button";
  return <C className={cn(styles({ variant }), className)} {...p} />;
}
