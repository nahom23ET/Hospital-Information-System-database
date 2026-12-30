"use client";
import Link from "next/link";
import { usePathname } from "next/navigation";

export function SiteNav({ label, links }: { label: string; links: { href: string; label: string }[] }) {
  const path = usePathname();
  return (
    <nav aria-label={label} className="max-md:order-last max-md:-mx-3 max-md:w-full">
      <ul className="flex flex-wrap gap-1">
        {links.map((x) => {
          const on = path === x.href || path.startsWith(x.href + "/");
          return <li key={x.href}><Link href={x.href} aria-current={on ? "page" : undefined} className={`flex min-h-11 items-center rounded-lg px-3 font-semibold ${on ? "bg-primary-soft text-primary" : "hover:bg-raised"}`}>{x.label}</Link></li>;
        })}
      </ul>
    </nav>
  );
}
