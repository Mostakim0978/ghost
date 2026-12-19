# Ghost — System Architecture

## 1. Layered Clean Architecture
```text
lib/
  core/
    database/   # 23 normalized Drift SQLite tables, schema migrations, WAL durability
    errors/     # Typed domain & infrastructure exceptions
    l10n/       # English & Bengali (বাংলা) localization
    network/    # Connectivity monitoring abstraction
    security/   # RBAC engine, --dart-define EnvConfig, FlutterSecureStorage session store
    sync/       # Persistent outbox SyncEngine (exponential backoff, idempotent RPCs, conflicts)
    utils/      # Integer-paisa Money, Asia/Dhaka BillingClock, ID generators, validators
  features/
    authentication/   organizations/   dashboard/   customers/   services/
    billing/          payments/        dues/        staff/       expenses/
    reports/          notifications/   backups/     settings/
  shared/
    providers/  # Riverpod dependency injection & reactive Drift streams
    routing/    # 5-tab bottom navigation shell (Dashboard, Customers, Bills, Payments, More)
    themes/     # Premium Dark & Light Navy/Blue/Cyan Material 3 themes
    widgets/    # Reusable StatusBadge, KpiMetricCard, SkeletonListLoader, EmptyStateView
supabase/
  migrations/   # 0001 initial 23-table schema, 0002 RLS/RBAC, 0003 ACID RPCs, 0004 triggers/indexes
  functions/    # Edge Functions: monthly-billing-cron, send-fcm-notification
  policies/     # Private Storage bucket policies (backups, receipts, expenses)
  seed.sql      # System roles and 24 granular permissions
```

## 2. Financial Integrity Invariants
1. **Integer Paisa Only**: All prices, totals, discounts, adjustments, payments, allocations, and expenses are stored as 64-bit integers (`BIGINT` in PostgreSQL, `INTEGER` in SQLite).
2. **Append-Only Financial Ledger**:
   - `payments` rows are never hard-deleted or mutated for financial fields (enforced by PostgreSQL trigger `trg_payments_immutable` and local domain rules).
   - Corrections create compensating `entry_type = 'reversal'` entries with negative `amount_paisa` and `reversed_payment_id`.
   - Finalized invoices cannot be deleted (`trg_invoices_no_delete`); adjustments append rows to `adjustments`.
3. **Multi-Collector Offline Concurrency**:
   - Payments push via `record_payment_idempotent` PostgreSQL RPC using `SELECT ... FOR UPDATE` on the invoice row and unique `(organization_id, idempotency_key)`.
   - Concurrent offline collections from different staff members are safely accumulated without losing transactions or applying naive last-write-wins.
4. **Row Level Security & Defense-in-Depth**:
   - Every organization-owned table enforces `organization_id IN (SELECT auth_user_org_ids())` and `user_has_permission(organization_id, '<perm>')`.
   - Service-role keys are strictly confined to Supabase Edge Functions and never embedded in mobile binaries.


---
© 2026 Mostakim. All Rights Reserved.
