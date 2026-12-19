# Changelog

All notable changes to **Ghost** are documented in this file.

## [1.0.0] - 2026-12-18
### Added
- **23-Table Normalized Database Schema** in both Supabase PostgreSQL (`supabase/migrations/`) and local SQLite via Drift (`lib/core/database/`), with strict `organization_id` tenancy, UUID primary keys, and integer paisa monetary columns.
- **Row Level Security & ACID Financial RPCs** (`record_payment_idempotent`, `reverse_payment`, `apply_invoice_adjustment`, `generate_monthly_invoices`), immutability triggers for finalized payments/invoices/audit logs, and Supabase Edge Functions (`monthly-billing-cron`, `send-fcm-notification`).
- **Automatic Monthly Billing Engine** with `Asia/Dhaka` timezone handling, leap-year & month-end billing day clamping, custom per-customer pricing, carry-forward unpaid arrears, duplicate invoice prevention, append-only adjustments, and suspension/cancellation handling.
- **Append-Only Payment & Receipt Engine** with idempotency keys, full/partial payment allocation, Cash/bKash/Nagad/Rocket/Bank/Other methods, compensating reversals, and PDF receipt generation with SHA-256 checksums.
- **7-Bucket Due Management** (`Today's Due`, `Tomorrow's Due`, `Upcoming Due`, `Overdue`, `Partial`, `Old Outstanding`, `Paid`) with semantic color badges.
- **Offline-First Cloud Sync Engine** with persistent `sync_queue`, exponential backoff retry, idempotent append-only financial push, and version conflict resolution.
- **Encrypted Backup & Restore Engine** using PBKDF2-HMAC-SHA256 + AES-256-GCM + SHA-256 integrity verification with Owner-only transactional restore.
- **9 Financial & Staff Reports** separating Collected Cash, Recognized Revenue, Outstanding Balances, and Expenses with PDF & Excel (`.xlsx`) export.
- **Enterprise Dark/Light UI** (Navy/Blue/Cyan), English & Bengali (`বাংলা`) localization, 5-tab navigation (`Dashboard`, `Customers`, `Bills`, `Payments`, `More`), and all 21 core modules.
- **Automated QA Suite** (17 verified unit, DB migration, concurrency, RBAC, backup integrity, report export, and widget tests) and Android APK/AAB + iOS IPA/TestFlight build configurations.

### Fixed
- Guarded `_AuthScreenState._submit` with `if (!mounted) return;` before reading Riverpod state after post-auth navigation disposal.
- Made `EmptyStateView` scrollable to eliminate vertical RenderFlex overflow on compact/landscape viewports.


---
© 2026 Mostakim. All Rights Reserved.
