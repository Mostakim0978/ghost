# Ghost Public Website — Worldwide Domain & Hosting Guide

**© 2026 Mostakim. All Rights Reserved.**

The Ghost public website lives in `website/` and connects securely to the exact same Supabase backend as the Ghost mobile app (`app_releases` read-only + `submit_website_inquiry` RPC).

---

## 1. Connect Live Supabase Backend (Public Anon Key Only)
Edit `website/config.js` (or configure GitHub Actions secrets `SUPABASE_URL` and `SUPABASE_ANON_KEY`):
```js
supabaseUrl: "https://<your-project>.supabase.co",
supabaseAnonKey: "<your-public-anon-key>", // NEVER use service_role
```
Apply migration `supabase/migrations/20260101000005_website_public_leads_and_releases.sql` via `supabase db push`.

---

## 2. Publish Worldwide with HTTPS & Custom Domain

### Option A: GitHub Pages (Zero-Cost Global CDN, Included Workflow)
1. Push this repository to GitHub (e.g. `Mostakim0978/ghost`).
2. In GitHub repo **Settings → Pages**, set Source to **GitHub Actions**.
3. Push to `main` (or trigger `.github/workflows/deploy_website.yml`).
4. To bind a custom domain (e.g. `ghostbilling.app` or `www.ghostbilling.app`):
   - Add a file `website/CNAME` containing your domain name (e.g. `ghostbilling.app`).
   - At your DNS registrar, point `A` records to GitHub Pages IPs (`185.199.108.153`, `185.199.109.153`, `185.199.110.153`, `185.199.111.153`) and `CNAME` for `www` -> `mostakim0978.github.io`.
   - Enable **Enforce HTTPS** in GitHub Pages settings.

### Option B: Cloudflare Pages / Vercel / Netlify
- **Publish directory**: `website`
- **Build command**: none (static zero-build Vanilla HTML/CSS/JS for maximum global speed)
- Security headers (`website/_headers` and `website/vercel.json`) apply HSTS, CSP, and clickjacking protection automatically.

---

## 3. Publishing New Android APK Downloads
After building a signed obfuscated release APK:
```bash
flutter build apk --release --obfuscate --split-debug-info=build/symbols/android
sha256sum build/app/outputs/flutter-apk/app-release.apk
```
Copy the APK to `website/downloads/Ghost-v1.0.0-release.apk` (or upload to GitHub Releases / Supabase Storage public release bucket) and update `public.app_releases` with the download URL, file size, and SHA-256 checksum. Both the website and users can verify the checksum immediately.
