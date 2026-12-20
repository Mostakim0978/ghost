-- ============================================================================
-- GHOST — Migration 0005: Public Website Inquiries & App Release Metadata
-- Copyright (c) 2026 Mostakim. All Rights Reserved.
-- Additive migration only: preserves all 23 existing billing tables untouched.
-- Connects the public Ghost website and Ghost mobile app to the same backend
-- securely via Row Level Security and server-side validated RPCs.
-- ============================================================================

-- 1. Public contact / enterprise inquiry & iOS App Store waitlist table
CREATE TABLE IF NOT EXISTS public.website_inquiries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    inquiry_type TEXT NOT NULL CHECK (inquiry_type IN ('contact', 'enterprise', 'ios_waitlist', 'support')),
    full_name TEXT NOT NULL CHECK (char_length(trim(full_name)) BETWEEN 2 AND 120),
    email TEXT NOT NULL CHECK (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    phone TEXT DEFAULT '',
    organization_name TEXT DEFAULT '',
    message TEXT NOT NULL DEFAULT '' CHECK (char_length(message) <= 4000),
    source_domain TEXT DEFAULT '',
    status TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'reviewed', 'replied', 'archived')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Public read-only release registry (Android APK download & iOS App Store status)
CREATE TABLE IF NOT EXISTS public.app_releases (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    platform TEXT NOT NULL CHECK (platform IN ('android', 'ios')),
    version_name TEXT NOT NULL,
    version_code INTEGER NOT NULL CHECK (version_code > 0),
    release_channel TEXT NOT NULL DEFAULT 'production' CHECK (release_channel IN ('production', 'testflight', 'beta')),
    availability_status TEXT NOT NULL DEFAULT 'available' CHECK (availability_status IN ('available', 'testflight', 'coming_soon')),
    download_url TEXT NOT NULL,
    sha256_checksum TEXT NOT NULL DEFAULT '',
    file_size_mb NUMERIC(6, 2) DEFAULT 0,
    release_notes TEXT NOT NULL DEFAULT '',
    is_latest BOOLEAN NOT NULL DEFAULT TRUE,
    published_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Enable strict Row Level Security
ALTER TABLE public.website_inquiries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_releases ENABLE ROW LEVEL SECURITY;

-- website_inquiries: anonymous visitors can NEVER SELECT, UPDATE, or DELETE inquiries.
-- Submissions must go through the validated submit_website_inquiry RPC.
-- Only authenticated organization owners can view inquiries in the backend.
CREATE POLICY website_inquiries_owner_select ON public.website_inquiries
    FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.organization_members om
            WHERE om.user_id = auth.uid()
              AND om.role_code = 'owner'
              AND om.status = 'active'
              AND om.deleted_at IS NULL
        )
    );

-- app_releases: safe public read-only catalog for download links & checksum verification
CREATE POLICY app_releases_public_read ON public.app_releases
    FOR SELECT
    USING (TRUE);

-- Server-side validated RPC for submitting public website contact / iOS waitlist requests
CREATE OR REPLACE FUNCTION public.submit_website_inquiry(
    p_inquiry_type TEXT,
    p_full_name TEXT,
    p_email TEXT,
    p_phone TEXT DEFAULT '',
    p_organization_name TEXT DEFAULT '',
    p_message TEXT DEFAULT '',
    p_source_domain TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_id UUID;
    v_clean_email TEXT := lower(trim(COALESCE(p_email, '')));
    v_clean_name TEXT := trim(COALESCE(p_full_name, ''));
BEGIN
    IF p_inquiry_type NOT IN ('contact', 'enterprise', 'ios_waitlist', 'support') THEN
        RAISE EXCEPTION 'Invalid inquiry type';
    END IF;

    IF char_length(v_clean_name) < 2 OR char_length(v_clean_name) > 120 THEN
        RAISE EXCEPTION 'Please enter a valid full name (2-120 characters).';
    END IF;

    IF v_clean_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
        RAISE EXCEPTION 'Please enter a valid email address.';
    END IF;

    IF char_length(COALESCE(p_message, '')) > 4000 THEN
        RAISE EXCEPTION 'Message exceeds maximum length.';
    END IF;

    INSERT INTO public.website_inquiries (
        inquiry_type, full_name, email, phone,
        organization_name, message, source_domain
    ) VALUES (
        p_inquiry_type, v_clean_name, v_clean_email,
        left(trim(COALESCE(p_phone, '')), 30),
        left(trim(COALESCE(p_organization_name, '')), 120),
        trim(COALESCE(p_message, '')),
        left(trim(COALESCE(p_source_domain, '')), 120)
    )
    RETURNING id INTO v_id;

    RETURN jsonb_build_object(
        'ok', TRUE,
        'inquiry_id', v_id,
        'received_at', NOW()
    );
END;
$$;

-- Allow anon and authenticated clients to execute the validated RPC only
GRANT EXECUTE ON FUNCTION public.submit_website_inquiry(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;

-- Seed initial Ghost v1.0.0 release metadata (idempotent)
INSERT INTO public.app_releases (
    platform, version_name, version_code, release_channel,
    availability_status, download_url, sha256_checksum, file_size_mb, release_notes, is_latest
)
SELECT
    'android', '1.0.0', 1, 'production', 'available',
    'https://github.com/Mostakim0978/ghost/releases/download/v1.0.0/Ghost-v1.0.0-release.apk',
    'b5396fdff9229f14684f6a1d0f648d0f88bd8154de3339d85b3f9f21c92c551f',
    67.50,
    'Initial production release of Ghost (BDT offline-first billing, R8 + Dart obfuscation).',
    TRUE
WHERE NOT EXISTS (
    SELECT 1 FROM public.app_releases WHERE platform = 'android' AND version_name = '1.0.0'
);

INSERT INTO public.app_releases (
    platform, version_name, version_code, release_channel,
    availability_status, download_url, sha256_checksum, file_size_mb, release_notes, is_latest
)
SELECT
    'ios', '1.0.0', 1, 'testflight', 'coming_soon',
    'https://github.com/Mostakim0978/ghost/releases/download/v1.0.0/Ghost-v1.0.0-unsigned.ipa',
    'a9f0a9318d612f0111268c29976438c31f8d4e67ca79361934e7150832a01c4c',
    10.90,
    'Unsigned obfuscated iOS IPA (AltStore / SideStore / Sideloadly) ahead of official Apple App Store launch.',
    TRUE
WHERE NOT EXISTS (
    SELECT 1 FROM public.app_releases WHERE platform = 'ios' AND version_name = '1.0.0'
);

CREATE INDEX IF NOT EXISTS idx_website_inquiries_created ON public.website_inquiries (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_app_releases_platform_latest ON public.app_releases (platform, is_latest);
