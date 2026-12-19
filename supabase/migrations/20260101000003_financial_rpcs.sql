-- Copyright (c) 2026 Mostakim. All Rights Reserved.
-- ============================================================================
-- Ghost — Migration 0003: Transactional Financial RPCs
-- Protects invoice balances with row-level locks, idempotency keys,
-- append-only payment rules, and server-side RBAC checks.
-- ============================================================================

-- Helper: recalculate an invoice's paid_paisa, remaining_paisa, and status
CREATE OR REPLACE FUNCTION public.recalculate_invoice_balance(p_invoice_id UUID)
RETURNS public.invoices
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_inv public.invoices;
    v_paid BIGINT;
    v_adj BIGINT;
    v_discount BIGINT;
    v_total BIGINT;
    v_remaining BIGINT;
    v_status TEXT;
    v_dhaka_today DATE;
BEGIN
    SELECT * INTO v_inv
    FROM public.invoices
    WHERE id = p_invoice_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invoice % not found', p_invoice_id;
    END IF;

    IF v_inv.status = 'CANCELLED' THEN
        RETURN v_inv;
    END IF;

    -- Sum all adjustments on this invoice
    SELECT
        COALESCE(SUM(CASE WHEN adjustment_type = 'discount' THEN ABS(amount_paisa) ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN adjustment_type <> 'discount' THEN amount_paisa ELSE 0 END), 0)
    INTO v_discount, v_adj
    FROM public.adjustments
    WHERE invoice_id = p_invoice_id;

    -- Sum all payment allocations (payments positive, reversals negative)
    SELECT COALESCE(SUM(allocated_paisa), 0)
    INTO v_paid
    FROM public.payment_allocations
    WHERE invoice_id = p_invoice_id;

    IF v_paid < 0 THEN
        v_paid := 0;
    END IF;

    v_total := GREATEST(0, v_inv.subtotal_paisa + v_inv.carry_forward_paisa - v_discount + v_adj);
    v_remaining := GREATEST(0, v_total - v_paid);

    v_dhaka_today := (NOW() AT TIME ZONE 'Asia/Dhaka')::DATE;

    IF v_remaining = 0 THEN
        v_status := 'PAID';
    ELSIF v_paid > 0 THEN
        v_status := 'PARTIAL';
    ELSIF (v_inv.due_date AT TIME ZONE 'Asia/Dhaka')::DATE < v_dhaka_today THEN
        v_status := 'OVERDUE';
    ELSE
        v_status := 'DUE';
    END IF;

    UPDATE public.invoices
    SET
        discount_paisa = v_discount,
        adjustment_paisa = v_adj,
        total_paisa = v_total,
        paid_paisa = v_paid,
        remaining_paisa = v_remaining,
        status = v_status,
        version = version + 1,
        updated_at = NOW()
    WHERE id = p_invoice_id
    RETURNING * INTO v_inv;

    RETURN v_inv;
END;
$$;

-- RPC: Record a payment idempotently inside a transaction (safe for concurrent staff offline sync)
CREATE OR REPLACE FUNCTION public.record_payment_idempotent(
    p_payment_id UUID,
    p_org_id UUID,
    p_customer_id UUID,
    p_invoice_id UUID,
    p_amount_paisa BIGINT,
    p_payment_method TEXT,
    p_transaction_reference TEXT,
    p_payment_date TIMESTAMPTZ,
    p_note TEXT,
    p_receipt_number TEXT,
    p_idempotency_key TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_existing public.payments;
    v_inv public.invoices;
    v_payment public.payments;
    v_actor UUID := auth.uid();
    v_role TEXT;
BEGIN
    IF NOT public.user_has_permission(p_org_id, 'payments.collect') THEN
        RAISE EXCEPTION 'Forbidden: missing payments.collect permission';
    END IF;

    IF p_amount_paisa <= 0 THEN
        RAISE EXCEPTION 'Payment amount must be positive integer paisa';
    END IF;

    -- Idempotency check: return existing payment without duplicating
    SELECT * INTO v_existing
    FROM public.payments
    WHERE organization_id = p_org_id AND idempotency_key = p_idempotency_key;

    IF FOUND THEN
        SELECT * INTO v_inv FROM public.invoices WHERE id = v_existing.invoice_id;
        RETURN jsonb_build_object(
            'duplicate', TRUE,
            'payment', row_to_json(v_existing),
            'invoice', row_to_json(v_inv)
        );
    END IF;

    -- Lock invoice row to serialize concurrent collectors
    SELECT * INTO v_inv
    FROM public.invoices
    WHERE id = p_invoice_id AND organization_id = p_org_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invoice not found in organization';
    END IF;

    IF v_inv.status = 'CANCELLED' THEN
        RAISE EXCEPTION 'Cannot record payment against a cancelled invoice';
    END IF;

    -- Insert append-only payment
    INSERT INTO public.payments (
        id, organization_id, customer_id, invoice_id, idempotency_key,
        amount_paisa, payment_method, transaction_reference, payment_date,
        received_by, note, receipt_number, entry_type, sync_status
    ) VALUES (
        p_payment_id, p_org_id, p_customer_id, p_invoice_id, p_idempotency_key,
        p_amount_paisa, p_payment_method, COALESCE(p_transaction_reference, ''),
        COALESCE(p_payment_date, NOW()), v_actor, COALESCE(p_note, ''),
        p_receipt_number, 'payment', 'synced'
    )
    RETURNING * INTO v_payment;

    -- Allocate payment to invoice
    INSERT INTO public.payment_allocations (
        organization_id, payment_id, invoice_id, allocated_paisa
    ) VALUES (
        p_org_id, v_payment.id, p_invoice_id, p_amount_paisa
    );

    -- Create receipt record
    INSERT INTO public.receipts (
        organization_id, payment_id, invoice_id, customer_id,
        receipt_number, issued_by
    ) VALUES (
        p_org_id, v_payment.id, p_invoice_id, p_customer_id,
        p_receipt_number, v_actor
    );

    -- Recalculate invoice status & remaining due safely
    v_inv := public.recalculate_invoice_balance(p_invoice_id);

    -- Append audit log
    v_role := public.user_org_role(p_org_id);
    INSERT INTO public.audit_logs (
        organization_id, actor_id, actor_role, action,
        entity_type, entity_id, after_data
    ) VALUES (
        p_org_id, v_actor, v_role, 'payment.recorded',
        'payment', v_payment.id::TEXT, row_to_json(v_payment)::JSONB
    );

    RETURN jsonb_build_object(
        'duplicate', FALSE,
        'overpaid_paisa', GREATEST(0, (v_inv.paid_paisa - v_inv.total_paisa)),
        'payment', row_to_json(v_payment),
        'invoice', row_to_json(v_inv)
    );
END;
$$;

-- RPC: Reverse a finalized payment via append-only compensating entry (never deletes original)
CREATE OR REPLACE FUNCTION public.reverse_payment(
    p_org_id UUID,
    p_original_payment_id UUID,
    p_reason TEXT,
    p_idempotency_key TEXT,
    p_reversal_receipt_number TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_orig public.payments;
    v_rev public.payments;
    v_inv public.invoices;
    v_actor UUID := auth.uid();
    v_role TEXT;
BEGIN
    IF NOT public.user_has_permission(p_org_id, 'payments.reverse') THEN
        RAISE EXCEPTION 'Forbidden: missing payments.reverse permission';
    END IF;

    SELECT * INTO v_orig
    FROM public.payments
    WHERE id = p_original_payment_id AND organization_id = p_org_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Original payment not found';
    END IF;

    IF v_orig.is_reversed OR v_orig.entry_type <> 'payment' THEN
        RAISE EXCEPTION 'Payment has already been reversed or is a reversal entry';
    END IF;

    -- Insert compensating reversal payment
    INSERT INTO public.payments (
        organization_id, customer_id, invoice_id, idempotency_key,
        amount_paisa, payment_method, transaction_reference, payment_date,
        received_by, note, receipt_number, entry_type, reversed_payment_id, sync_status
    ) VALUES (
        p_org_id, v_orig.customer_id, v_orig.invoice_id, p_idempotency_key,
        -ABS(v_orig.amount_paisa), v_orig.payment_method, v_orig.transaction_reference, NOW(),
        v_actor, 'REVERSAL: ' || COALESCE(p_reason, 'Correction'),
        p_reversal_receipt_number, 'reversal', v_orig.id, 'synced'
    )
    RETURNING * INTO v_rev;

    -- Mark original as reversed (internal flag only)
    UPDATE public.payments
    SET is_reversed = TRUE
    WHERE id = v_orig.id;

    -- Negative allocation to restore invoice due
    INSERT INTO public.payment_allocations (
        organization_id, payment_id, invoice_id, allocated_paisa
    ) VALUES (
        p_org_id, v_rev.id, v_orig.invoice_id, -ABS(v_orig.amount_paisa)
    );

    v_inv := public.recalculate_invoice_balance(v_orig.invoice_id);

    v_role := public.user_org_role(p_org_id);
    INSERT INTO public.audit_logs (
        organization_id, actor_id, actor_role, action,
        entity_type, entity_id, before_data, after_data
    ) VALUES (
        p_org_id, v_actor, v_role, 'payment.reversed',
        'payment', v_orig.id::TEXT, row_to_json(v_orig)::JSONB, row_to_json(v_rev)::JSONB
    );

    RETURN jsonb_build_object(
        'reversal', row_to_json(v_rev),
        'invoice', row_to_json(v_inv)
    );
END;
$$;

-- RPC: Apply append-only invoice adjustment (discount / late_fee / credit / debit / write_off)
CREATE OR REPLACE FUNCTION public.apply_invoice_adjustment(
    p_org_id UUID,
    p_invoice_id UUID,
    p_adjustment_type TEXT,
    p_amount_paisa BIGINT,
    p_reason TEXT,
    p_idempotency_key TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_inv public.invoices;
    v_adj public.adjustments;
    v_actor UUID := auth.uid();
    v_role TEXT;
BEGIN
    IF NOT public.user_has_permission(p_org_id, 'invoices.adjust') THEN
        RAISE EXCEPTION 'Forbidden: missing invoices.adjust permission';
    END IF;

    SELECT * INTO v_inv
    FROM public.invoices
    WHERE id = p_invoice_id AND organization_id = p_org_id
    FOR UPDATE;

    IF NOT FOUND OR v_inv.status = 'CANCELLED' THEN
        RAISE EXCEPTION 'Invoice not found or cancelled';
    END IF;

    INSERT INTO public.adjustments (
        organization_id, invoice_id, customer_id,
        adjustment_type, amount_paisa, reason, idempotency_key, created_by
    ) VALUES (
        p_org_id, p_invoice_id, v_inv.customer_id,
        p_adjustment_type, p_amount_paisa, p_reason, p_idempotency_key, v_actor
    )
    ON CONFLICT (organization_id, idempotency_key) DO NOTHING
    RETURNING * INTO v_adj;

    v_inv := public.recalculate_invoice_balance(p_invoice_id);

    v_role := public.user_org_role(p_org_id);
    INSERT INTO public.audit_logs (
        organization_id, actor_id, actor_role, action,
        entity_type, entity_id, after_data
    ) VALUES (
        p_org_id, v_actor, v_role, 'invoice.adjusted',
        'invoice', p_invoice_id::TEXT, row_to_json(v_adj)::JSONB
    );

    RETURN jsonb_build_object(
        'adjustment', row_to_json(v_adj),
        'invoice', row_to_json(v_inv)
    );
END;
$$;

-- RPC: Generate monthly invoices for an organization (Asia/Dhaka timezone, month-end & leap-year safe)
CREATE OR REPLACE FUNCTION public.generate_monthly_invoices(
    p_org_id UUID,
    p_year INTEGER,
    p_month INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_org public.organizations;
    v_period public.billing_periods;
    v_period_key TEXT := format('%04s-%02s', p_year, p_month);
    v_month_start DATE := make_date(p_year, p_month, 1);
    v_month_end DATE := (make_date(p_year, p_month, 1) + INTERVAL '1 month - 1 day')::DATE;
    v_last_day INTEGER := EXTRACT(DAY FROM v_month_end)::INTEGER;
    v_cust RECORD;
    v_sub RECORD;
    v_inv_id UUID;
    v_inv_num TEXT;
    v_seq INTEGER;
    v_subtotal BIGINT;
    v_carry BIGINT;
    v_bill_day INTEGER;
    v_issue_ts TIMESTAMPTZ;
    v_due_ts TIMESTAMPTZ;
    v_created_count INTEGER := 0;
    v_skipped_count INTEGER := 0;
BEGIN
    IF auth.uid() IS NOT NULL AND NOT public.user_has_permission(p_org_id, 'billing.generate') THEN
        RAISE EXCEPTION 'Forbidden: missing billing.generate permission';
    END IF;

    SELECT * INTO v_org FROM public.organizations WHERE id = p_org_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Organization not found';
    END IF;

    INSERT INTO public.billing_periods (
        organization_id, period_key, year, month, start_date, end_date, timezone, status, generated_at, generated_by
    ) VALUES (
        p_org_id, v_period_key, p_year, p_month, v_month_start, v_month_end, v_org.timezone, 'billed', NOW(), auth.uid()
    )
    ON CONFLICT (organization_id, period_key) DO UPDATE
    SET status = 'billed', generated_at = NOW(), updated_at = NOW()
    RETURNING * INTO v_period;

    SELECT COUNT(*) INTO v_seq
    FROM public.invoices
    WHERE organization_id = p_org_id
      AND billing_period_id = v_period.id;

    FOR v_cust IN
        SELECT c.*
        FROM public.customers c
        WHERE c.organization_id = p_org_id
          AND c.account_status = 'active'
          AND c.deleted_at IS NULL
        ORDER BY c.customer_code
    LOOP
        -- Prevent duplicate invoice for customer + billing period
        IF EXISTS (
            SELECT 1 FROM public.invoices
            WHERE organization_id = p_org_id
              AND customer_id = v_cust.id
              AND billing_period_id = v_period.id
        ) THEN
            v_skipped_count := v_skipped_count + 1;
            CONTINUE;
        END IF;

        -- Sum active subscriptions
        SELECT COALESCE(SUM(COALESCE(cs.custom_price_paisa, s.monthly_price_paisa)), 0),
               MIN(COALESCE(cs.billing_day_override, s.billing_day, v_org.default_billing_day))
        INTO v_subtotal, v_bill_day
        FROM public.customer_services cs
        JOIN public.services s ON s.id = cs.service_id
        WHERE cs.organization_id = p_org_id
          AND cs.customer_id = v_cust.id
          AND cs.status = 'active'
          AND cs.deleted_at IS NULL
          AND s.is_active = TRUE
          AND s.deleted_at IS NULL;

        IF v_subtotal <= 0 THEN
            v_skipped_count := v_skipped_count + 1;
            CONTINUE;
        END IF;

        -- Carry forward unpaid balances from prior non-cancelled invoices
        SELECT COALESCE(SUM(remaining_paisa), 0)
        INTO v_carry
        FROM public.invoices
        WHERE organization_id = p_org_id
          AND customer_id = v_cust.id
          AND billing_period_id <> v_period.id
          AND status IN ('DUE', 'PARTIAL', 'OVERDUE');

        v_bill_day := LEAST(GREATEST(COALESCE(v_bill_day, v_org.default_billing_day), 1), v_last_day);
        v_issue_ts := (make_date(p_year, p_month, v_bill_day)::TIMESTAMP AT TIME ZONE v_org.timezone);
        v_due_ts := ((make_date(p_year, p_month, v_bill_day) + v_org.default_grace_days)::TIMESTAMP AT TIME ZONE v_org.timezone);

        v_seq := v_seq + 1;
        v_inv_num := format('%s-%04s%02s-%06s', v_org.invoice_id_prefix, p_year, p_month, v_seq);
        v_inv_id := gen_random_uuid();

        INSERT INTO public.invoices (
            id, organization_id, customer_id, billing_period_id,
            invoice_number, idempotency_key, issue_date, due_date,
            subtotal_paisa, carry_forward_paisa, discount_paisa, adjustment_paisa,
            total_paisa, paid_paisa, remaining_paisa, status, is_finalized, created_by
        ) VALUES (
            v_inv_id, p_org_id, v_cust.id, v_period.id,
            v_inv_num, format('inv:%s:%s:%s', p_org_id, v_cust.id, v_period_key),
            v_issue_ts, v_due_ts,
            v_subtotal, v_carry, 0, 0,
            v_subtotal + v_carry, 0, v_subtotal + v_carry,
            CASE WHEN (v_due_ts AT TIME ZONE v_org.timezone)::DATE < (NOW() AT TIME ZONE v_org.timezone)::DATE THEN 'OVERDUE' ELSE 'DUE' END,
            TRUE, auth.uid()
        );

        FOR v_sub IN
            SELECT cs.id AS cs_id, s.id AS s_id, s.name,
                   COALESCE(cs.custom_price_paisa, s.monthly_price_paisa) AS price_paisa
            FROM public.customer_services cs
            JOIN public.services s ON s.id = cs.service_id
            WHERE cs.organization_id = p_org_id
              AND cs.customer_id = v_cust.id
              AND cs.status = 'active'
              AND cs.deleted_at IS NULL
              AND s.is_active = TRUE
        LOOP
            INSERT INTO public.invoice_items (
                organization_id, invoice_id, customer_service_id, service_id,
                description, quantity, unit_price_paisa, line_total_paisa
            ) VALUES (
                p_org_id, v_inv_id, v_sub.cs_id, v_sub.s_id,
                v_sub.name || ' (' || v_period_key || ')', 1, v_sub.price_paisa, v_sub.price_paisa
            );
        END LOOP;

        v_created_count := v_created_count + 1;
    END LOOP;

    RETURN jsonb_build_object(
        'period_key', v_period_key,
        'created_count', v_created_count,
        'skipped_count', v_skipped_count
    );
END;
$$;
