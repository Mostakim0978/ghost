-- Copyright (c) 2026 Mostakim. All Rights Reserved.
-- ============================================================================
-- Ghost — Migration 0002: Row Level Security & Backend RBAC Policies
-- Enforces strict organization isolation and role-based permissions in Postgres.
-- ============================================================================

-- Helper: return all active organization_ids for the authenticated user
CREATE OR REPLACE FUNCTION public.auth_user_org_ids()
RETURNS SETOF UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT organization_id
    FROM public.organization_members
    WHERE user_id = auth.uid()
      AND status = 'active'
      AND deleted_at IS NULL;
$$;

-- Helper: return user's active role_code in a specific organization
CREATE OR REPLACE FUNCTION public.user_org_role(p_org_id UUID)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT role_code
    FROM public.organization_members
    WHERE organization_id = p_org_id
      AND user_id = auth.uid()
      AND status = 'active'
      AND deleted_at IS NULL
    LIMIT 1;
$$;

-- Helper: check whether current user has a granular permission in an org
CREATE OR REPLACE FUNCTION public.user_has_permission(p_org_id UUID, p_permission_code TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.organization_members om
        JOIN public.role_permissions rp ON rp.role_id = om.role_id AND rp.granted = TRUE
        JOIN public.permissions p ON p.id = rp.permission_id
        WHERE om.organization_id = p_org_id
          AND om.user_id = auth.uid()
          AND om.status = 'active'
          AND om.deleted_at IS NULL
          AND p.code = p_permission_code
    )
    OR public.user_org_role(p_org_id) = 'owner';
$$;

-- Enable RLS on all 23 tables
ALTER TABLE public.organizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.organization_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.billing_periods ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_allocations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.adjustments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sync_queue ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.backup_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;

-- 1. organizations
CREATE POLICY org_select ON public.organizations
    FOR SELECT USING (id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY org_insert ON public.organizations
    FOR INSERT WITH CHECK (auth.uid() IS NOT NULL);
CREATE POLICY org_update ON public.organizations
    FOR UPDATE USING (public.user_org_role(id) = 'owner');

-- 2. profiles
CREATE POLICY profiles_select ON public.profiles
    FOR SELECT USING (
        id = auth.uid()
        OR id IN (
            SELECT om.user_id FROM public.organization_members om
            WHERE om.organization_id IN (SELECT public.auth_user_org_ids())
        )
    );
CREATE POLICY profiles_insert ON public.profiles
    FOR INSERT WITH CHECK (id = auth.uid());
CREATE POLICY profiles_update ON public.profiles
    FOR UPDATE USING (id = auth.uid());

-- 3-5. roles, permissions, role_permissions
CREATE POLICY permissions_select ON public.permissions
    FOR SELECT USING (auth.uid() IS NOT NULL);

CREATE POLICY roles_select ON public.roles
    FOR SELECT USING (
        organization_id IS NULL
        OR organization_id IN (SELECT public.auth_user_org_ids())
    );
CREATE POLICY roles_manage ON public.roles
    FOR ALL USING (
        organization_id IS NOT NULL
        AND public.user_has_permission(organization_id, 'staff.manage_roles')
    );

CREATE POLICY role_permissions_select ON public.role_permissions
    FOR SELECT USING (
        organization_id IS NULL
        OR organization_id IN (SELECT public.auth_user_org_ids())
    );
CREATE POLICY role_permissions_manage ON public.role_permissions
    FOR ALL USING (
        organization_id IS NOT NULL
        AND public.user_has_permission(organization_id, 'staff.manage_roles')
    );

-- 6. organization_members
CREATE POLICY org_members_select ON public.organization_members
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY org_members_insert ON public.organization_members
    FOR INSERT WITH CHECK (
        public.user_has_permission(organization_id, 'staff.manage')
        OR (user_id = auth.uid() AND role_code = 'owner')
    );
CREATE POLICY org_members_update ON public.organization_members
    FOR UPDATE USING (public.user_has_permission(organization_id, 'staff.manage'));

-- 7. customers (Staff cannot permanently delete customers; archive/edit controlled by permission)
CREATE POLICY customers_select ON public.customers
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY customers_insert ON public.customers
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'customers.write'));
CREATE POLICY customers_update ON public.customers
    FOR UPDATE USING (public.user_has_permission(organization_id, 'customers.write'));
CREATE POLICY customers_delete_owner_only ON public.customers
    FOR DELETE USING (public.user_org_role(organization_id) = 'owner');

-- 8. services
CREATE POLICY services_select ON public.services
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY services_insert ON public.services
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'services.write'));
CREATE POLICY services_update ON public.services
    FOR UPDATE USING (public.user_has_permission(organization_id, 'services.write'));

-- 9. customer_services
CREATE POLICY customer_services_select ON public.customer_services
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY customer_services_insert ON public.customer_services
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'customers.write'));
CREATE POLICY customer_services_update ON public.customer_services
    FOR UPDATE USING (public.user_has_permission(organization_id, 'customers.write'));

-- 10-12. billing_periods, invoices, invoice_items (no hard deletes on finalized invoices)
CREATE POLICY billing_periods_select ON public.billing_periods
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY billing_periods_write ON public.billing_periods
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'billing.generate'));
CREATE POLICY billing_periods_update ON public.billing_periods
    FOR UPDATE USING (public.user_has_permission(organization_id, 'billing.generate'));

CREATE POLICY invoices_select ON public.invoices
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY invoices_insert ON public.invoices
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'invoices.write'));
CREATE POLICY invoices_update ON public.invoices
    FOR UPDATE USING (public.user_has_permission(organization_id, 'invoices.write'));

CREATE POLICY invoice_items_select ON public.invoice_items
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY invoice_items_insert ON public.invoice_items
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'invoices.write'));

-- 13-15. payments, payment_allocations, receipts (APPEND-ONLY — no UPDATE/DELETE by collectors)
CREATE POLICY payments_select ON public.payments
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY payments_insert ON public.payments
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'payments.collect'));
-- Reversals happen via SECURITY DEFINER RPC reverse_payment; direct UPDATE/DELETE is denied.

CREATE POLICY payment_allocations_select ON public.payment_allocations
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY payment_allocations_insert ON public.payment_allocations
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'payments.collect'));

CREATE POLICY receipts_select ON public.receipts
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY receipts_insert ON public.receipts
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'payments.collect'));

-- 16. expenses
CREATE POLICY expenses_select ON public.expenses
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY expenses_insert ON public.expenses
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'expenses.write'));
CREATE POLICY expenses_update ON public.expenses
    FOR UPDATE USING (public.user_has_permission(organization_id, 'expenses.write'));

-- 17. adjustments (append-only financial adjustment)
CREATE POLICY adjustments_select ON public.adjustments
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY adjustments_insert ON public.adjustments
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'invoices.adjust'));

-- 18. audit_logs (append-only read by admins/owners/managers)
CREATE POLICY audit_logs_select ON public.audit_logs
    FOR SELECT USING (public.user_has_permission(organization_id, 'audit.view'));
CREATE POLICY audit_logs_insert ON public.audit_logs
    FOR INSERT WITH CHECK (organization_id IN (SELECT public.auth_user_org_ids()));

-- 19. notifications
CREATE POLICY notifications_select ON public.notifications
    FOR SELECT USING (
        organization_id IN (SELECT public.auth_user_org_ids())
        AND (user_id IS NULL OR user_id = auth.uid())
    );
CREATE POLICY notifications_insert ON public.notifications
    FOR INSERT WITH CHECK (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY notifications_update ON public.notifications
    FOR UPDATE USING (
        organization_id IN (SELECT public.auth_user_org_ids())
        AND (user_id IS NULL OR user_id = auth.uid())
    );

-- 20. devices
CREATE POLICY devices_select ON public.devices
    FOR SELECT USING (
        user_id = auth.uid()
        OR public.user_has_permission(organization_id, 'staff.manage')
    );
CREATE POLICY devices_insert ON public.devices
    FOR INSERT WITH CHECK (
        user_id = auth.uid()
        AND organization_id IN (SELECT public.auth_user_org_ids())
    );
CREATE POLICY devices_update ON public.devices
    FOR UPDATE USING (
        user_id = auth.uid()
        OR public.user_has_permission(organization_id, 'staff.manage')
    );

-- 21. sync_queue
CREATE POLICY sync_queue_select ON public.sync_queue
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY sync_queue_insert ON public.sync_queue
    FOR INSERT WITH CHECK (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY sync_queue_update ON public.sync_queue
    FOR UPDATE USING (organization_id IN (SELECT public.auth_user_org_ids()));

-- 22. backup_logs (Owner controls backup restoration)
CREATE POLICY backup_logs_select ON public.backup_logs
    FOR SELECT USING (public.user_has_permission(organization_id, 'backups.manage'));
CREATE POLICY backup_logs_insert ON public.backup_logs
    FOR INSERT WITH CHECK (public.user_has_permission(organization_id, 'backups.manage'));

-- 23. app_settings (Owner controls organization settings)
CREATE POLICY app_settings_select ON public.app_settings
    FOR SELECT USING (organization_id IN (SELECT public.auth_user_org_ids()));
CREATE POLICY app_settings_write ON public.app_settings
    FOR ALL USING (public.user_has_permission(organization_id, 'settings.manage'));
