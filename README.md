# Ghost

**Enterprise Offline-First Billing & Subscription Management System — BDT (৳)**

Ghost is a production-ready Flutter + Drift + Riverpod + Supabase + FCM billing platform designed for ISPs, broadband/WiFi operators, cable/DTH networks, and recurring-service businesses operating in Bangladesh (`Asia/Dhaka`, BDT `৳`).

## Key Capabilities
- **100% Offline-First with SQLite (Drift)**: Full CRUD, billing generation, payment collection, PDF receipt generation, and financial reporting work without internet. Every write atomically updates local SQLite (WAL mode), logs an immutable audit entry, and enqueues an idempotent sync outbox operation.
- **Zero Floating-Point Money**: Every monetary column and calculation uses integer **paisa** (`1 BDT = 100 paisa`).
- **23 Normalized Tables** mirrored identically across local SQLite (Drift) and Supabase PostgreSQL with Row Level Security (RLS), `organization_id` tenant isolation, and ACID PostgreSQL RPCs.
- **Automatic Monthly Billing Engine**: Handles custom per-customer pricing, multiple services per customer, leap years, month-end clamping (`billing_day = 31` -> Feb 28/29), `Asia/Dhaka` timezone boundaries, carry-forward arrears, append-only discounts/adjustments, duplicate prevention, and service suspension/cancellation.
- **Append-Only Financial Ledger**: Idempotent payment processing (`Cash`, `bKash`, `Nagad`, `Rocket`, `Bank`, `Other`), full & partial payments, multi-collector offline concurrency safety, compensating reversals (no silent deletion), and downloadable PDF receipts.
- **7-View Due Management**: Today's Due, Tomorrow's Due, Upcoming Due, Overdue Customers, Partial Payments, Old Outstanding Balances, and Paid Customers with color badges (`Green = Paid`, `Yellow = Partial`, `Red = Due/Overdue`).
- **9 Financial & Staff Reports**: Explicitly separates **Collected Cash**, **Recognized Revenue**, **Outstanding Balances**, and **Expenses**, with **PDF** and **Excel (`.xlsx`)** exports.
- **Enterprise RBAC & Security**: 5 roles (`Owner`, `Admin`, `Manager`, `Collector`, `Viewer`), configurable role permissions, backend RLS enforcement, AES-256-GCM + PBKDF2 + SHA-256 encrypted backups, Owner-only atomic restore, immutable audit logs, and device management.
- **Bilingual Enterprise UI**: Dark & Light themes (Navy/Blue/Cyan palette) with English & Bengali (`বাংলা`) language support.

## Quick Start
```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter test
flutter analyze
```

See:
- [Architecture Guide](docs/ARCHITECTURE.md)
- [Setup Guide](docs/SETUP.md)
- [Deployment Guide (Android APK/AAB & iOS IPA/TestFlight)](docs/DEPLOYMENT.md)
- [Dependency List](docs/DEPENDENCIES.md)
- [Changelog](CHANGELOG.md)
- [Implementation Checklist](CHECKLIST.md)


---
© 2026 Mostakim. All Rights Reserved.
