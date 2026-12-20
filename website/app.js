/*
 * Copyright (c) 2026 Mostakim. All Rights Reserved.
 * Proprietary and confidential.
 * Ghost Public Website — Live Supabase Integration & Interactive Controls
 */
(function () {
  "use strict";

  const cfg = window.GHOST_CONFIG || {};
  const hasSupabase =
    typeof cfg.supabaseUrl === "string" &&
    cfg.supabaseUrl.trim().length > 0 &&
    typeof cfg.supabaseAnonKey === "string" &&
    cfg.supabaseAnonKey.trim().length > 0 &&
    !cfg.supabaseAnonKey.includes("service_role");

  // 1. Mobile Navigation Drawer
  const header = document.getElementById("site-header");
  const menuBtn = document.getElementById("mobile-menu-toggle");
  if (header && menuBtn) {
    menuBtn.addEventListener("click", () => {
      const open = header.classList.toggle("nav-open");
      menuBtn.setAttribute("aria-expanded", String(open));
      menuBtn.textContent = open ? "Close" : "Menu";
    });

    header.querySelectorAll("a").forEach((link) => {
      link.addEventListener("click", () => {
        header.classList.remove("nav-open");
        menuBtn.setAttribute("aria-expanded", "false");
        menuBtn.textContent = "Menu";
      });
    });
  }

  // 2. Load Live Release Metadata (Android APK + iOS App Store Status) from Same Supabase Backend
  async function loadReleaseMetadata() {
    const fallback = (cfg.fallbackReleases || {});
    let android = fallback.android || null;
    let ios = fallback.ios || null;

    if (hasSupabase) {
      try {
        const endpoint =
          cfg.supabaseUrl.replace(/\/$/, "") +
          "/rest/v1/app_releases?is_latest=eq.true&select=platform,version_name,file_size_mb,download_url,sha256_checksum,availability_status,release_notes";
        const res = await fetch(endpoint, {
          headers: {
            apikey: cfg.supabaseAnonKey,
            Authorization: "Bearer " + cfg.supabaseAnonKey,
          },
        });
        if (res.ok) {
          const rows = await res.json();
          if (Array.isArray(rows)) {
            rows.forEach((row) => {
              if (row.platform === "android") android = row;
              if (row.platform === "ios") ios = row;
            });
          }
        }
      } catch (_) {
        // Resiliently fall back to static release metadata
      }
    }

    if (android) {
      const verEl = document.getElementById("android-version");
      const sizeEl = document.getElementById("android-size");
      const shaEl = document.getElementById("android-sha256");
      const btnEl = document.getElementById("android-download-btn");
      if (verEl && android.version_name) verEl.textContent = "v" + android.version_name;
      if (sizeEl && android.file_size_mb) sizeEl.textContent = Number(android.file_size_mb).toFixed(1) + " MB";
      if (shaEl && android.sha256_checksum) shaEl.textContent = android.sha256_checksum;
      if (btnEl && android.download_url) btnEl.setAttribute("href", android.download_url);
    }

    if (ios) {
      const iosVerEl = document.getElementById("ios-version");
      const iosSizeEl = document.getElementById("ios-size");
      const iosShaEl = document.getElementById("ios-sha256");
      const iosBtnEl = document.getElementById("ios-download-btn");
      const iosStatusEl = document.getElementById("ios-status-badge");
      if (iosVerEl && ios.version_name) iosVerEl.textContent = "v" + ios.version_name;
      if (iosSizeEl && ios.file_size_mb) iosSizeEl.textContent = Number(ios.file_size_mb).toFixed(1) + " MB";
      if (iosShaEl && ios.sha256_checksum) iosShaEl.textContent = ios.sha256_checksum;
      if (iosBtnEl && ios.download_url) iosBtnEl.setAttribute("href", ios.download_url);
      if (iosStatusEl && ios.availability_status) {
        const map = {
          available: "Live on App Store",
          testflight: "TestFlight Beta Ready",
          coming_soon: "IPA Available · App Store Soon",
        };
        iosStatusEl.textContent = map[ios.availability_status] || "IPA Available · App Store Soon";
      }
    }
  }

  // 3. Copy SHA-256 Checksum Controls (Android APK + iOS IPA)
  function bindCopyChecksum(buttonId, codeId) {
    const btn = document.getElementById(buttonId);
    const code = document.getElementById(codeId);
    if (!btn || !code) return;
    btn.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(code.textContent.trim());
        btn.textContent = "Copied";
        setTimeout(() => {
          btn.textContent = "Copy SHA-256";
        }, 2000);
      } catch (_) {
        btn.textContent = "Select & Copy";
      }
    });
  }
  bindCopyChecksum("copy-sha256-btn", "android-sha256");
  bindCopyChecksum("copy-ios-sha256-btn", "ios-sha256");

  // 4. Secure Contact & iOS App Store Waitlist Form -> Supabase submit_website_inquiry RPC
  const form = document.getElementById("ghost-contact-form");
  const statusEl = document.getElementById("contact-form-status");
  const submitBtn = document.getElementById("contact-submit-btn");

  function setStatus(type, message) {
    if (!statusEl) return;
    statusEl.className = "form-status visible " + type;
    statusEl.textContent = message;
  }

  if (form) {
    form.addEventListener("submit", async (event) => {
      event.preventDefault();

      // Bot honeypot trap
      const trap = document.getElementById("website-trap");
      if (trap && trap.value.trim().length > 0) {
        setStatus("success", "Thank you. Your inquiry has been received.");
        form.reset();
        return;
      }

      const fullName = (document.getElementById("contact-name")?.value || "").trim();
      const email = (document.getElementById("contact-email")?.value || "").trim();
      const phone = (document.getElementById("contact-phone")?.value || "").trim();
      const org = (document.getElementById("contact-org")?.value || "").trim();
      const inquiryType = document.getElementById("contact-type")?.value || "contact";
      const message = (document.getElementById("contact-message")?.value || "").trim();

      if (fullName.length < 2) {
        setStatus("error", "Please enter your full name (at least 2 characters).");
        return;
      }
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
        setStatus("error", "Please enter a valid email address.");
        return;
      }

      if (submitBtn) {
        submitBtn.disabled = true;
        submitBtn.textContent = "Sending...";
      }

      try {
        if (hasSupabase) {
          const rpcUrl =
            cfg.supabaseUrl.replace(/\/$/, "") + "/rest/v1/rpc/submit_website_inquiry";
          const res = await fetch(rpcUrl, {
            method: "POST",
            headers: {
              "Content-Type": "application/json",
              apikey: cfg.supabaseAnonKey,
              Authorization: "Bearer " + cfg.supabaseAnonKey,
            },
            body: JSON.stringify({
              p_inquiry_type: inquiryType,
              p_full_name: fullName,
              p_email: email,
              p_phone: phone,
              p_organization_name: org,
              p_message: message,
              p_source_domain: window.location.hostname || "ghost-web",
            }),
          });

          if (!res.ok) {
            const errData = await res.json().catch(() => ({}));
            throw new Error(errData.message || "Unable to submit request. Please try again.");
          }
          setStatus(
            "success",
            "Thank you, " + fullName + ". Your message was securely recorded in Ghost's backend. Mostakim's team will respond shortly."
          );
          form.reset();
        } else {
          // Local/preview verification mode when Supabase URL is not yet bound
          setStatus(
            "success",
            "Validated locally for " + fullName + " (" + email + "). Connect SUPABASE_URL & SUPABASE_ANON_KEY in website/config.js to persist directly to your live Ghost Supabase backend."
          );
          form.reset();
        }
      } catch (err) {
        setStatus("error", err instanceof Error ? err.message : "Submission failed.");
      } finally {
        if (submitBtn) {
          submitBtn.disabled = false;
          submitBtn.textContent = "Send Inquiry";
        }
      }
    });
  }

  // Quick-select iOS Waitlist when clicking iOS notification button
  const iosWaitlistBtn = document.getElementById("ios-waitlist-trigger");
  if (iosWaitlistBtn) {
    iosWaitlistBtn.addEventListener("click", () => {
      const typeSelect = document.getElementById("contact-type");
      if (typeSelect) typeSelect.value = "ios_waitlist";
    });
  }

  loadReleaseMetadata();
})();
