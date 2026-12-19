# Ghost — Implementation & QA Verification Checklist

## Core Modules (21 / 21)
- [x] 1. Authentication & Account Management (PBKDF2-salted offline auth + Supabase Auth bridge)
- [x] 2. Multi-Organization Management (create, switch, strict `organization_id` isolation)
- [x] 3. Multiple Admin & Staff Management (Owner, Admin, Manager, Collector, Viewer + configurable role permissions)
- [x] 4. Customer Management (CRUD, archive/restore, search by Name/ID/Phone/Serial, filter by Service/Status, complete history)
- [x] 5. Customer Serial Number System (`CUS-000001` & unique per-org serial numbers)
- [x] 6. Service Management (WiFi, Dish/DTH, Internet Packages, unlimited custom services, per-customer pricing)
- [x] 7. Monthly Automatic Billing Engine (`Asia/Dhaka`, leap years, month-end clamping, carry-forward, duplicate prevention)
- [x] 8. Invoice Management (unique numbers, line items, discounts/adjustments, cancel preserving history)
- [x] 9. Payment Collection (idempotency keys, transactions, allocations, append-only reversals, 6 methods)
- [x] 10. Partial Payment (accurate balance recalculation & `PARTIAL` -> `PAID` status transitions)
- [x] 11. Due & Overdue Management (7 dedicated screens/views with Green/Yellow/Red indicators)
- [x] 12. Payment Receipts (auto-numbered, downloadable/printable PDF with SHA-256 checksum)
- [x] 13. Expense Management (categories, vendor, payment method, soft-delete, audit trail)
- [x] 14. Financial Reports (9 reports separating Collected Cash, Recognized Revenue, Outstanding, Expenses; PDF & Excel export)
- [x] 15. Staff Collection Reports (per-staff totals & payment method breakdown)
- [x] 16. Notifications & Reminders (in-app inbox, local notifications, FCM device registration & Edge Function)
- [x] 17. Cloud Synchronization (persistent outbox, exponential backoff, idempotent RPCs, conflict resolution)
- [x] 18. Offline Database (23 Drift SQLite tables, WAL durability, integer paisa, UUID PKs, migrations)
- [x] 19. Backup & Restore (AES-256-GCM + PBKDF2 + SHA-256 integrity, Owner-only atomic restore)
- [x] 20. Audit Logs (immutable append-only trail + device session management)
- [x] 21. Application Settings (Dark/Light theme, English/Bengali language, Owner billing settings)

## Automated Quality Assurance Verification
- [x] Integer-paisa arithmetic & zero floating-point drift
- [x] Leap year (`2024-02-29`), month-end clamping, and `Asia/Dhaka` timezone boundaries
- [x] Duplicate invoice prevention & duplicate payment idempotency
- [x] Partial payment allocation, append-only payment reversal, and PDF receipt bytes
- [x] 7-bucket DueClassifier accuracy
- [x] Offline persistence across DB close & reopen (simulated app/device restart)
- [x] Internet disconnect during payment & automatic sync recovery
- [x] Cloud failure exponential backoff retry & non-financial conflict resolution
- [x] Concurrent offline payments by multiple staff members
- [x] RBAC enforcement (Owner, Admin, Manager, Collector, Viewer)
- [x] AES-256-GCM backup encryption, wrong passphrase rejection, tamper rejection & full restore
- [x] SQLite database schema migration (`v1` -> `v2`) without data loss
- [x] All 9 financial reports + valid PDF and Excel (`.xlsx`) export binaries
- [x] End-to-end Flutter widget onboarding & 5-tab navigation flow
- [x] `flutter analyze` zero issues
- [x] Android Release APK & Android Release AAB compiled and verified
- [x] iOS IPA & TestFlight build configuration (`Info.plist`, `ExportOptions.plist`, Fastlane, GitHub Actions CI)


---
© 2026 Mostakim. All Rights Reserved.
