-- Copyright (c) 2026 Mostakim. All Rights Reserved.
-- ============================================================================
-- Ghost — Consolidated Security & Storage Policy Reference
-- Apply Supabase Storage bucket policies for encrypted backups and receipts.
-- ============================================================================

-- Private buckets (never public)
INSERT INTO storage.buckets (id, name, public)
VALUES
    ('billmaster-backups', 'billmaster-backups', FALSE),
    ('billmaster-receipts', 'billmaster-receipts', FALSE),
    ('billmaster-expenses', 'billmaster-expenses', FALSE)
ON CONFLICT (id) DO NOTHING;

-- Object path convention: <organization_id>/<filename>
CREATE POLICY storage_backups_org_access ON storage.objects
    FOR ALL
    USING (
        bucket_id = 'billmaster-backups'
        AND (storage.foldername(name))[1]::UUID IN (SELECT public.auth_user_org_ids())
        AND public.user_has_permission((storage.foldername(name))[1]::UUID, 'backups.manage')
    );

CREATE POLICY storage_receipts_org_access ON storage.objects
    FOR ALL
    USING (
        bucket_id = 'billmaster-receipts'
        AND (storage.foldername(name))[1]::UUID IN (SELECT public.auth_user_org_ids())
    );

CREATE POLICY storage_expenses_org_access ON storage.objects
    FOR ALL
    USING (
        bucket_id = 'billmaster-expenses'
        AND (storage.foldername(name))[1]::UUID IN (SELECT public.auth_user_org_ids())
    );
