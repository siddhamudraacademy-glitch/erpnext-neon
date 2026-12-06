# ERPNext Console (Next.js 16 · REST API · Dashboard)

Next.js App Router app on top of the hardened `erpnext` Neon Postgres database in [`../migrations`](../migrations).
It connects **only** as the least-privilege `erp_backend` role, so every query is subject to row-level security,
column-level grants and the audited `SECURITY DEFINER` workflows. The app holds no business rules of its own:
stock, totals, ledger postings and state transitions are enforced by the database.

## Quick start (Windows PowerShell)

```powershell
cd web
Copy-Item .env.example .env.local   # then fill in real values
npm.cmd install
npm.cmd run dev                      # http://localhost:3000 (browser prompts for Basic auth)
```

> PowerShell blocks `npm.ps1` by default; use `npm.cmd` / `npx.cmd` or run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

| Variable | Purpose |
| :--- | :--- |
| `DATABASE_URL` | Pooled Neon URL for `erp_backend`. The app refuses to boot with `neondb_owner`. |
| `ERP_COMPANY_ID` / `ERP_USER_ID` | Tenant and acting user set with `set_config(..., true)` on every transaction. Drives RLS and audit attribution. |
| `DASHBOARD_USER` / `DASHBOARD_PASSWORD` | HTTP Basic auth for the dashboard and API (password ≥ 12 chars). |

## Architecture

```mermaid
flowchart LR
  B["Browser / API client"] -->|"Basic auth"| P["proxy.ts"]
  P --> UI["Dashboard pages (RSC + Suspense)"]
  P --> API["REST Route Handlers /api/*"]
  UI --> SA["Server Actions (re-check auth)"]
  SA --> L["lib/erp.ts service layer"]
  API --> L
  UI --> L
  L -->|"withTenant(): BEGIN + set_config(app.company_id, app.user_id)"| DB[("Neon Postgres: erp_backend, RLS, column grants, audited workflows")]
```

- `src/lib/db.ts` — `pg` pool plus `withTenant()`, which wraps every unit of work in one transaction with tenant context.
- `src/lib/erp.ts` — all SQL. Mutations call database workflows (`confirm_sales_order`, `record_invoice_payment`, ...); tenant and actor come from `current_setting(...)`, never from request input.
- `src/lib/errors.ts` — maps SQLSTATEs to safe HTTP errors (`P0001` business rule → 422, `42501` → 403, `23505` → 409; anything unexpected → 500 with server-side logging only).
- `src/proxy.ts` + `src/lib/auth.ts` — constant-time Basic auth that fails closed. Server Actions re-verify it.
- Security headers: `X-Frame-Options: DENY`, `nosniff`, HSTS, `Referrer-Policy`, `Permissions-Policy`; `X-Powered-By` removed.

## REST API

All responses are `{ "data": ... }` or `{ "error": "..." }`. Everything except `/api/health` requires Basic auth.

| Method | Path | Description |
| :--- | :--- | :--- |
| GET | `/api/health` | Public liveness and database check |
| GET | `/api/dashboard` | KPIs, recent orders, reorder alerts |
| GET, POST | `/api/customers` | List or create customers |
| GET, POST | `/api/items` | List or create items |
| GET, POST | `/api/sales-orders` | List or create draft orders (`{ customer_id, warehouse_id, lines: [{ item_id, quantity, unit_price?, discount_amount?, tax_rate? }] }`) |
| GET | `/api/sales-orders/:id` | Order with lines |
| POST | `/api/sales-orders/:id/confirm` · `deliver` · `invoice` · `cancel` | Workflow transitions (`cancel` accepts `{ reason? }`) |
| GET | `/api/invoices` | Invoices with balances |
| POST | `/api/invoices/:id/payments` | `{ amount, payment_method, reference_no? }` posts Cash/AR GL entries |
| GET | `/api/payments` | Payments |
| POST | `/api/payments/:id/void` | `{ reason }` voids and posts a reversing GL entry |
| GET, POST | `/api/purchase-orders` | List or create draft POs |
| POST | `/api/purchase-orders/:id/submit` · `receive` | Receiving posts the stock ledger and Inventory/AP GL entries |
| GET | `/api/inventory` | Per-warehouse stock valuation |
| GET | `/api/reports/trial-balance` · `ar-aging` · `sales-summary` | Financial reports |
| GET | `/api/audit-logs?limit=100` | Immutable audit trail |

```powershell
$cred = Get-Credential   # DASHBOARD_USER / DASHBOARD_PASSWORD
Invoke-RestMethod http://localhost:3000/api/dashboard -Credential $cred -AllowUnencryptedAuthentication
```

## Verification

```powershell
npm.cmd run build
npm.cmd run start
powershell -ExecutionPolicy Bypass -File scripts/smoke-test.ps1   # 42 checks: auth, every endpoint and page, validation, full order-to-cash
```

> The smoke test's last section writes one real sales order, invoice and payment to the configured database.

## Scope and next steps

- **Auth is a single shared Basic-auth account** that maps to one tenant and user (`ERP_COMPANY_ID` / `ERP_USER_ID`). For multiple real users, swap `proxy.ts` for an identity provider (for example Clerk or Auth0) and derive `app.company_id` / `app.user_id` from the session inside `withTenant()`.
- Basic auth sends credentials on every request, so only serve this over HTTPS outside localhost.
