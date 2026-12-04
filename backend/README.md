# TalentHub Egypt — backend (Supabase)

The blueprint uses **Supabase instead of a custom Node.js API**. This folder contains the PostgreSQL schema, Row Level Security, seed data, storage buckets, and Edge Functions.

## Setup

1. Create a project at [supabase.com](https://supabase.com).
2. SQL editor: run the files in `supabase/migrations/` **in order**:
   - `0001_schema.sql`
   - `0002_rls.sql`
   - `0003_seed.sql`
   - `0004_storage.sql`
   - `0005_functions.sql`
   - `0006_contact_request_responses.sql`
   - `0007_api_role_grants.sql`
3. Auth → Email: enable confirmations (required before dashboard access).
   - Auth → URL Configuration: set the Site URL to the deployed frontend URL and add its exact URL to the redirect allow-list. For local Angular development, allow `http://localhost:4200/**` and `http://127.0.0.1:4200/**`.
   - To customize hosted confirmation emails, configure a custom SMTP provider first, then copy the subject from `supabase/config.toml` and the HTML from `supabase/templates/confirmation.html` into Auth → Emails → Templates → Confirm signup.
4. Promote one user to admin after they register:

```sql
update public.profiles set role = 'admin' where email = 'you@example.com';
```

5. Copy **Project URL** and **anon public** key into `frontend/src/environments/environment.ts`. Never put the service-role key in the frontend or in git.

## Edge Functions

- Deploy `supabase/functions/delete-account` for the account deletion control. It validates the signed-in user, then uses the server-side service-role key to delete that user's Auth account; related database rows cascade from `auth.users`.
- Deploy `supabase/functions/expire-requests` only if you want the scheduled 14-day request expiry job.

## Optional expiry job

Deploy `supabase/functions/expire-requests` and schedule it daily, or run:

```sql
select public.expire_stale_requests();
```

## What RLS enforces

- Anonymous users discover approved talent through `talent_public`; the private `talent_profiles` table withholds date of birth, emails, and guardian data.
- Only verified organisations can insert contact requests.
- `audit_log` is insert-only for admins.
- Role cannot be changed by the account owner.
- Contact requests can only be accepted or declined through the talent-owned response function.
