-- Copyright (c) 2026 Mostakim. All Rights Reserved.
-- ============================================================================
-- Ghost — Migration 0004: Performance Indexes & Immutability Triggers
-- ============================================================================

-- Generic updated_at trigger
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;

-- Append-only guard for payments: prevent DELETE or mutating financial columns
CREATE OR REPLACE FUNCTION public.guard_payment_immutability()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Finalized payments cannot be deleted; use reverse_payment RPC.';
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF OLD.amount_paisa <> NEW.amount_paisa
           OR OLD.invoice_id <> NEW.invoice_id
           OR OLD.customer_id <> NEW.customer_id
           OR OLD.payment_method <> NEW.payment_method
           OR OLD.receipt_number <> NEW.receipt_number
           OR OLD.received_by <> NEW.received_by
           OR OLD.entry_type <> NEW.entry_type THEN
            RAISE EXCEPTION 'Financial fields of finalized payments are immutable.';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_payments_immutable
    BEFORE UPDATE OR DELETE ON public.payments
    FOR EACH ROW EXECUTE FUNCTION public.guard_payment_immutability();

-- Guard against silent deletion of finalized invoices
CREATE OR REPLACE FUNCTION public.guard_invoice_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.is_finalized THEN
        RAISE EXCEPTION 'Finalized invoices cannot be deleted; mark status as CANCELLED instead.';
    END IF;
    RETURN OLD;
END;
$$;

CREATE TRIGGER trg_invoices_no_delete
    BEFORE DELETE ON public.invoices
    FOR EACH ROW EXECUTE FUNCTION public.guard_invoice_delete();

-- Guard audit_logs immutability
CREATE OR REPLACE FUNCTION public.guard_audit_log_immutability()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Audit logs are strictly append-only and cannot be modified or deleted.';
END;
$$;

CREATE TRIGGER trg_audit_logs_immutable
    BEFORE UPDATE OR DELETE ON public.audit_logs
    FOR EACH ROW EXECUTE FUNCTION public.guard_audit_log_immutability();

-- Apply updated_at triggers
CREATE TRIGGER trg_organizations_updated_at BEFORE UPDATE ON public.organizations FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_profiles_updated_at BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_org_members_updated_at BEFORE UPDATE ON public.organization_members FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_customers_updated_at BEFORE UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_services_updated_at BEFORE UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_customer_services_updated_at BEFORE UPDATE ON public.customer_services FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_billing_periods_updated_at BEFORE UPDATE ON public.billing_periods FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_invoices_updated_at BEFORE UPDATE ON public.invoices FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_expenses_updated_at BEFORE UPDATE ON public.expenses FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_devices_updated_at BEFORE UPDATE ON public.devices FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_sync_queue_updated_at BEFORE UPDATE ON public.sync_queue FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE TRIGGER trg_app_settings_updated_at BEFORE UPDATE ON public.app_settings FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- High-value composite indexes for multi-tenant queries & reports
CREATE INDEX IF NOT EXISTS idx_org_members_user ON public.organization_members (user_id, organization_id) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_customers_org_status ON public.customers (organization_id, account_status) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_customers_org_phone ON public.customers (organization_id, phone);
CREATE INDEX IF NOT EXISTS idx_customers_org_serial ON public.customers (organization_id, serial_number);
CREATE INDEX IF NOT EXISTS idx_services_org_active ON public.services (organization_id, is_active) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_customer_services_org_cust ON public.customer_services (organization_id, customer_id, status);
CREATE INDEX IF NOT EXISTS idx_invoices_org_status_due ON public.invoices (organization_id, status, due_date);
CREATE INDEX IF NOT EXISTS idx_invoices_org_customer ON public.invoices (organization_id, customer_id, issue_date DESC);
CREATE INDEX IF NOT EXISTS idx_invoice_items_invoice ON public.invoice_items (invoice_id);
CREATE INDEX IF NOT EXISTS idx_payments_org_date ON public.payments (organization_id, payment_date DESC);
CREATE INDEX IF NOT EXISTS idx_payments_org_staff ON public.payments (organization_id, received_by, payment_date DESC);
CREATE INDEX IF NOT EXISTS idx_payments_invoice ON public.payments (invoice_id);
CREATE INDEX IF NOT EXISTS idx_payment_allocations_invoice ON public.payment_allocations (invoice_id);
CREATE INDEX IF NOT EXISTS idx_expenses_org_date ON public.expenses (organization_id, expense_date DESC) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_audit_logs_org_time ON public.audit_logs (organization_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notifications_user_status ON public.notifications (organization_id, user_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_sync_queue_org_status ON public.sync_queue (organization_id, status, next_retry_at);
CREATE INDEX IF NOT EXISTS idx_backup_logs_org_time ON public.backup_logs (organization_id, created_at DESC);
