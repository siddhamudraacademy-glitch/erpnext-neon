# ERPNext on Neon: Hardened Postgres + Next.js Console

A security-focused, multi-company ERP portfolio project:

- **Database (`migrations/`, `tests/`)**: Production-grade schema for Neon PostgreSQL 18 (`neon-apricot-sail` / database `erpnext`), with RLS, column-level least privilege, append-only ledgers, and audited workflows. Two rounds of adversarial testing found and fixed 14 vulnerabilities.
- **App (`web/`)**: Next.js 16 REST API + ERP dashboard that connects only as the least-privilege `erp_backend` role. See [web/README.md](./web/README.md).

```text
.
├── migrations/              # 001–006 versioned SQL migrations (applied to Neon)
├── tests/security_audit.sql # 24-test non-destructive security & workflow suite
├── SECURITY_AUDIT_REPORT.md # Findings, PoCs, root causes, remediations
└── web/                     # Next.js 16 app: REST API, dashboard, smoke tests
```

## Quick start

```powershell
cd web
Copy-Item .env.example .env.local   # fill in erp_backend URL + dashboard credentials
npm.cmd install
npm.cmd run dev                      # http://localhost:3000
```

## Migrations Applied

| Version | File | Summary |
| :--- | :--- | :--- |
| `001` | `migrations/001_core_schema.sql` | 20 normalized tables covering companies, users, customers, suppliers, warehouses, items, stock ledger, sales orders, invoices, purchase orders, chart of accounts, payments, double-entry GL, audit logs, and document sequences |
| `002` | `migrations/002_triggers_and_functions.sql` | Auto-totals triggers, stock ledger balance sync, invoice payment sync, append-only immutability guards, JSONB audit logging, concurrency-safe doc numbering, and transactional order/delivery/invoice/payment functions |
| `003` | `migrations/003_indexes_views_and_security.sql` | 100% FK index coverage (0 unindexed FKs), composite/partial/GIN full-text indexes, 4 `security_invoker` reporting views, least-privilege roles (`erp_app`, `erp_readonly`), and multi-tenant RLS |
| `004` | `migrations/004_seed_baseline.sql` | Default company (`COMP-001`), standard Chart of Accounts (`1000`–`5200`), main warehouse (`WH-MAIN`), admin user, and a verified end-to-end order-to-cash sample |
| `005` | `migrations/005_security_hardening.sql` | Composite tenant-safe FKs, column-level least privilege on `erp_app`, deferred double-entry GL balance trigger, duplicate-invoice lock, GL reversal on `void_payment()`, `post_journal_entry()`, and `set_user_role()` |
| `006` | `migrations/006_lifecycle_and_rbac_hardening.sql` | Post-issuance line-item immutability, draft-only order/PO insert guards, `cancel_sales_order()`, `submit_purchase_order()`, `receive_purchase_order()`, `set_user_active()` with last-admin lockout guard, `created_by` composite FKs, and full 11-table audit coverage |

## Production Database Roles (Neon)

| Login Role | Group Role | `BYPASSRLS` | Intended Use |
| :--- | :--- | :--- | :--- |
| `erp_backend` | `erp_app` | `false` | Production backend API / services (strict RLS + column-level least privilege) |
| `erp_analytics` | `erp_readonly` | `false` | BI dashboards & read-only reporting (strict RLS + `SELECT` only) |
| `neondb_owner` | Owner | `true` | Schema migrations & admin maintenance only (never use in app code) |

## Security Audit & Verification

See [SECURITY_AUDIT_REPORT.md](./SECURITY_AUDIT_REPORT.md) for both audit rounds' exploitation PoCs, root-cause analysis, and remediation steps (14 vulnerabilities discovered and fixed; 24/24 security & regression tests passing; 0 unindexed FKs).

Re-run the non-destructive security suite anytime. It must run as the database owner because it switches between `erp_backend` and `erp_analytics` to test them, and it ends with `ROLLBACK`:

```powershell
psql "$env:OWNER_DATABASE_URL" --pset pager=off -f tests/security_audit.sql
```

## Key Transactional Functions

```sql
-- 1. Generate next sequential document number safely under concurrency
SELECT public.next_doc_number(1, 'SO');

-- 2. Confirm a draft sales order (validates & reserves stock deadlock-free)
SELECT * FROM public.confirm_sales_order(<order_id>, <user_id>);

-- 3. Fulfill / deliver confirmed order (posts immutable stock ledger & releases reservation)
SELECT * FROM public.deliver_sales_order(<order_id>, <user_id>);

-- 4. Issue invoice + post balanced Double-Entry GL entries (DR AR / CR Sales + Tax)
SELECT * FROM public.create_invoice_from_order(<order_id>, <user_id>);

-- 5. Record customer payment + sync invoice status + post GL entries (DR Cash / CR AR)
SELECT * FROM public.record_invoice_payment(<invoice_id>, <amount>, 'bank_transfer', 'REF-001', <user_id>);
```

## Multi-Tenant Application Usage (RLS)

For application connections using a login role granted `erp_app` or `erp_readonly`, set the session tenant context inside each transaction:

```sql
BEGIN;
SET LOCAL app.company_id = '1';
SET LOCAL app.user_id = '1'; -- optional, captured in audit_logs
SELECT * FROM public.v_inventory_valuation;
COMMIT;
```

## Reporting Views

- `public.v_inventory_valuation` — live per-warehouse on-hand, reserved, available qty, reorder flag, and valuation
- `public.v_accounts_receivable_aging` — unpaid/overdue invoices bucketed by days overdue
- `public.v_sales_summary_monthly` — monthly invoiced, tax, collected, and outstanding totals
- `public.v_trial_balance` — Chart of Accounts double-entry trial balance
