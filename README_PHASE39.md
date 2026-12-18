# SmartTrade Phase 39 — Compliance & Risk Operations Center

## SQL
Run `admin-compliance-ops.sql` in Supabase SQL Editor before deployment.

## Features
- Admin-only compliance/risk operations queue
- Verification status and case status visibility
- Priority classification (low/normal/high/critical)
- Search and filters
- Create compliance cases from verification requests
- Review/update case status, priority and notes
- Audit events for case creation/update
- RLS and `support_is_admin()` protection
- Normal clients are redirected away from the admin center

## Deployment
Deploy the complete project to Vercel. Do not expose any service-role key.