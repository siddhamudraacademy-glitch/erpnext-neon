import type { Metadata } from "next";
import Link from "next/link";
import { Geist, Geist_Mono } from "next/font/google";
import "./globals.css";

const geistSans = Geist({ variable: "--font-geist-sans", subsets: ["latin"] });
const geistMono = Geist_Mono({ variable: "--font-geist-mono", subsets: ["latin"] });

export const metadata: Metadata = {
  title: "ERPNext Console",
  description: "Multi-tenant ERP dashboard on Neon Postgres with RLS-enforced least privilege",
  robots: { index: false, follow: false },
};

const nav = [
  { href: "/", label: "Overview" },
  { href: "/sales-orders", label: "Sales Orders" },
  { href: "/invoices", label: "Invoices & Payments" },
  { href: "/purchase-orders", label: "Purchase Orders" },
  { href: "/inventory", label: "Inventory" },
  { href: "/customers", label: "Customers" },
  { href: "/items", label: "Items" },
  { href: "/reports", label: "Reports" },
  { href: "/audit", label: "Audit Log" },
];

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="en" className={`${geistSans.variable} ${geistMono.variable} h-full antialiased`}>
      <body className="flex min-h-full font-sans">
        <aside className="hidden w-60 shrink-0 border-r border-slate-200 bg-white md:block">
          <div className="border-b border-slate-100 px-5 py-4">
            <p className="text-base font-semibold text-slate-900">ERPNext Console</p>
            <p className="text-xs text-slate-500">Neon · RLS · erp_backend</p>
          </div>
          <nav className="flex flex-col gap-0.5 p-3">
            {nav.map((item) => (
              <Link
                key={item.href}
                href={item.href}
                className="rounded-md px-3 py-2 text-sm text-slate-600 hover:bg-slate-100 hover:text-slate-900"
              >
                {item.label}
              </Link>
            ))}
          </nav>
        </aside>
        <div className="flex min-w-0 flex-1 flex-col">
          <nav className="flex gap-3 overflow-x-auto border-b border-slate-200 bg-white px-4 py-2 md:hidden">
            {nav.map((item) => (
              <Link key={item.href} href={item.href} className="whitespace-nowrap text-sm text-slate-600">
                {item.label}
              </Link>
            ))}
          </nav>
          <main className="mx-auto w-full max-w-7xl flex-1 p-6">{children}</main>
        </div>
      </body>
    </html>
  );
}
