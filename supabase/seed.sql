-- Copyright (c) 2026 Mostakim. All Rights Reserved.
-- ============================================================================
-- Ghost — Seed Data: System Roles & Granular Permissions Matrix
-- ============================================================================

INSERT INTO public.permissions (code, module, description) VALUES
    ('dashboard.view',       'dashboard',     'View organization dashboard and KPIs'),
    ('customers.view',       'customers',     'View customers and complete customer history'),
    ('customers.write',      'customers',     'Create, edit, archive, and restore customers'),
    ('customers.delete',     'customers',     'Permanently delete customers (Owner only)'),
    ('services.view',        'services',      'View service catalog'),
    ('services.write',       'services',      'Create and update services and pricing'),
    ('billing.generate',     'billing',       'Run monthly automatic billing engine'),
    ('invoices.view',        'invoices',      'View invoices and line items'),
    ('invoices.write',       'invoices',      'Create, update, and cancel invoices'),
    ('invoices.adjust',      'invoices',      'Apply discounts, credits, and adjustments'),
    ('payments.view',        'payments',      'View payments and receipts'),
    ('payments.collect',     'payments',      'Collect full and partial payments and issue receipts'),
    ('payments.reverse',     'payments',      'Reverse finalized payments via compensating entries'),
    ('expenses.view',        'expenses',      'View expenses'),
    ('expenses.write',       'expenses',      'Record and manage expenses'),
    ('reports.view',         'reports',       'View financial and staff collection reports'),
    ('reports.export',       'reports',       'Export PDF and Excel financial reports'),
    ('staff.view',           'staff',         'View organization members and staff'),
    ('staff.manage',         'staff',         'Invite, activate, suspend, and assign roles to staff'),
    ('staff.manage_roles',   'staff',         'Configure role permission matrices'),
    ('audit.view',           'audit',         'Inspect immutable audit logs'),
    ('backups.manage',       'backups',       'Create encrypted backups and verify integrity'),
    ('backups.restore',      'backups',       'Restore organization backups (Owner only)'),
    ('settings.manage',      'settings',      'Modify organization settings and billing configuration')
ON CONFLICT (code) DO NOTHING;

-- Global template roles (organization_id IS NULL)
INSERT INTO public.roles (organization_id, code, name, description, is_system) VALUES
    (NULL, 'owner',     'Owner',     'Full organization control including settings, permanent deletion, and backup restore', TRUE),
    (NULL, 'admin',     'Admin',     'Manages customers, services, invoices, payments, expenses, staff, and reports', TRUE),
    (NULL, 'manager',   'Manager',   'Oversees billing operations, dues, expenses, and staff collection reports', TRUE),
    (NULL, 'collector', 'Collector', 'Collects payments, issues receipts, and views customers/dues (cannot edit finalized payments or delete customers)', TRUE),
    (NULL, 'viewer',    'Viewer',    'Read-only access to dashboards, customers, bills, payments, and reports', TRUE)
ON CONFLICT (organization_id, code) DO NOTHING;

-- Owner gets all permissions
INSERT INTO public.role_permissions (organization_id, role_id, permission_id, granted)
SELECT NULL, r.id, p.id, TRUE
FROM public.roles r CROSS JOIN public.permissions p
WHERE r.organization_id IS NULL AND r.code = 'owner'
ON CONFLICT (role_id, permission_id) DO NOTHING;

-- Admin gets all except permanent customer deletion, backup restore, and owner org settings
INSERT INTO public.role_permissions (organization_id, role_id, permission_id, granted)
SELECT NULL, r.id, p.id, TRUE
FROM public.roles r JOIN public.permissions p
  ON p.code NOT IN ('customers.delete', 'backups.restore', 'settings.manage')
WHERE r.organization_id IS NULL AND r.code = 'admin'
ON CONFLICT (role_id, permission_id) DO NOTHING;

-- Manager
INSERT INTO public.role_permissions (organization_id, role_id, permission_id, granted)
SELECT NULL, r.id, p.id, TRUE
FROM public.roles r JOIN public.permissions p
  ON p.code IN (
    'dashboard.view', 'customers.view', 'customers.write',
    'services.view', 'billing.generate', 'invoices.view', 'invoices.write', 'invoices.adjust',
    'payments.view', 'payments.collect', 'expenses.view', 'expenses.write',
    'reports.view', 'reports.export', 'staff.view', 'audit.view'
  )
WHERE r.organization_id IS NULL AND r.code = 'manager'
ON CONFLICT (role_id, permission_id) DO NOTHING;

-- Collector
INSERT INTO public.role_permissions (organization_id, role_id, permission_id, granted)
SELECT NULL, r.id, p.id, TRUE
FROM public.roles r JOIN public.permissions p
  ON p.code IN (
    'dashboard.view', 'customers.view', 'services.view',
    'invoices.view', 'payments.view', 'payments.collect'
  )
WHERE r.organization_id IS NULL AND r.code = 'collector'
ON CONFLICT (role_id, permission_id) DO NOTHING;

-- Viewer
INSERT INTO public.role_permissions (organization_id, role_id, permission_id, granted)
SELECT NULL, r.id, p.id, TRUE
FROM public.roles r JOIN public.permissions p
  ON p.code IN (
    'dashboard.view', 'customers.view', 'services.view',
    'invoices.view', 'payments.view', 'expenses.view', 'reports.view'
  )
WHERE r.organization_id IS NULL AND r.code = 'viewer'
ON CONFLICT (role_id, permission_id) DO NOTHING;
