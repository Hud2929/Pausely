-- Pausely database changes. Paste this whole file into Supabase > SQL editor > Run.
-- Safe to run more than once. Replaces APPLY_2026-11-27.sql: everything that file did is included.
-- It runs as one transaction: if any statement fails, nothing is changed.
-- The result shown at the end is a checklist. Every line should say "ok".
-- Proven on a local copy of the schema by scripts/dbtest/run.sh.

BEGIN;

-- ======================== Part 1: pending since 2026-10-22 ========================

-- ===== Cancel-difficulty ratings (20260916 + 20261124 + 20261127 hardening) =====
CREATE TABLE IF NOT EXISTS public.cancel_difficulty_ratings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  service_name text NOT NULL CHECK (char_length(service_name) BETWEEN 1 AND 120),
  difficulty_rating integer NOT NULL CHECK (difficulty_rating BETWEEN 1 AND 5),
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz DEFAULT now()
);

-- Deduplicate on the computed canonical slug BEFORE normalizing rows so an already-installed
-- `cancel_difficulty_one_per_user` unique index never aborts with 23505 on mixed-case duplicates.
DELETE FROM public.cancel_difficulty_ratings r
USING (
    SELECT id,
           row_number() OVER (
               PARTITION BY user_id,
                   left(coalesce(nullif(trim(BOTH '-' FROM regexp_replace(lower(trim(service_name)), '[^a-z0-9]+', '-', 'g')), ''), 'service'), 120)
               ORDER BY created_at DESC NULLS LAST, id
           ) AS position
    FROM public.cancel_difficulty_ratings
    WHERE user_id IS NOT NULL
) ranked
WHERE r.id = ranked.id AND ranked.position > 1;

-- Normalize legacy mixed-case/unformatted names to canonical slugs before adding slug constraint.
UPDATE public.cancel_difficulty_ratings
SET service_name = left(
  coalesce(nullif(trim(BOTH '-' FROM regexp_replace(lower(trim(service_name)), '[^a-z0-9]+', '-', 'g')), ''), 'service'),
  120
)
WHERE service_name !~ '^[a-z0-9][a-z0-9-]{0,119}$';

DO $$
BEGIN
  ALTER TABLE public.cancel_difficulty_ratings
    ADD CONSTRAINT cancel_difficulty_service_slug
    CHECK (service_name ~ '^[a-z0-9][a-z0-9-]{0,119}$');
EXCEPTION WHEN duplicate_object THEN
  NULL;
END $$;

CREATE INDEX IF NOT EXISTS idx_cancel_difficulty_service_name
  ON public.cancel_difficulty_ratings (service_name);

CREATE UNIQUE INDEX IF NOT EXISTS cancel_difficulty_one_per_user
  ON public.cancel_difficulty_ratings (user_id, service_name) WHERE user_id IS NOT NULL;

ALTER TABLE public.cancel_difficulty_ratings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Anyone can insert difficulty ratings" ON public.cancel_difficulty_ratings;
DROP POLICY IF EXISTS "Anyone can read difficulty ratings" ON public.cancel_difficulty_ratings;
DROP POLICY IF EXISTS "Users add their own ratings" ON public.cancel_difficulty_ratings;

CREATE POLICY "Users add their own ratings"
  ON public.cancel_difficulty_ratings FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid());

-- Require at least 3 distinct ratings before exposing a service average publicly so individual/custom names stay private.
CREATE OR REPLACE VIEW public.service_difficulty_scores AS
SELECT
  service_name,
  ROUND(AVG(difficulty_rating)::numeric, 1) AS avg_difficulty,
  COUNT(*) AS rating_count
FROM public.cancel_difficulty_ratings
GROUP BY service_name
HAVING COUNT(*) >= 3;

GRANT SELECT ON public.service_difficulty_scores TO anon, authenticated;

-- ===== Deletion audit trail (20260917) =====
CREATE TABLE IF NOT EXISTS public.deletion_requests (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  email         text,
  requested_at  timestamptz NOT NULL DEFAULT now(),
  source        text NOT NULL DEFAULT 'in_app'
                CHECK (source IN ('in_app', 'web_form', 'email')),
  completed_at  timestamptz,
  notes         text
);

ALTER TABLE public.deletion_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.deletion_requests FROM anon, authenticated;

DROP POLICY IF EXISTS "No public access to deletion_requests" ON public.deletion_requests;
CREATE POLICY "No public access to deletion_requests"
  ON public.deletion_requests FOR ALL
  USING (false);

CREATE INDEX IF NOT EXISTS idx_deletion_requests_requested_at ON public.deletion_requests (requested_at);
CREATE INDEX IF NOT EXISTS idx_deletion_requests_user_id ON public.deletion_requests (user_id);

-- ===== Per-person settings (20261022a) =====
CREATE TABLE IF NOT EXISTS public.user_settings (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  referral_discount_used boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.user_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users manage their own settings" ON public.user_settings;
CREATE POLICY "Users manage their own settings"
  ON public.user_settings FOR ALL TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

-- ======================== Part 2: 2026-11-06 sweep ========================

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'cost')
       AND NOT EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'amount') THEN
        ALTER TABLE public.subscriptions RENAME COLUMN cost TO amount;
    END IF;
END $$;

ALTER TABLE public.subscriptions
    ADD COLUMN IF NOT EXISTS waste_score DECIMAL(5, 2),
    ADD COLUMN IF NOT EXISTS notify_before_days INTEGER,
    ADD COLUMN IF NOT EXISTS trial_ends_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS next_billing_date TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS paused_until TIMESTAMPTZ;

DO $$
BEGIN
    IF pg_catalog.to_regclass('public.user_profiles') IS NOT NULL THEN
        DROP POLICY IF EXISTS "Users can update own profile extended" ON public.user_profiles;
    END IF;

    IF pg_catalog.to_regclass('public.affiliates') IS NOT NULL THEN
        DROP POLICY IF EXISTS "Authenticated users can view active affiliates" ON public.affiliates;
        DROP POLICY IF EXISTS "Anyone can view affiliates" ON public.affiliates;
    END IF;

    IF pg_catalog.to_regclass('public.waitlist') IS NOT NULL THEN
        DROP POLICY IF EXISTS "Public can insert waitlist" ON public.waitlist;
    END IF;

    IF pg_catalog.to_regclass('public.referral_codes') IS NOT NULL THEN
        DROP POLICY IF EXISTS "Anyone can view referral codes for validation" ON public.referral_codes;
        DROP POLICY IF EXISTS "Users can update own referral code" ON public.referral_codes;
        ALTER TABLE public.referral_codes ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT now();

        EXECUTE $fn$
            CREATE OR REPLACE FUNCTION public.referral_code_exists(p_code text)
            RETURNS boolean
            LANGUAGE sql
            STABLE
            SECURITY DEFINER
            SET search_path = ''
            AS $body$
                SELECT EXISTS (SELECT 1 FROM public.referral_codes WHERE code = pg_catalog.upper(p_code));
            $body$
        $fn$;
        REVOKE ALL ON FUNCTION public.referral_code_exists(text) FROM public;
        GRANT EXECUTE ON FUNCTION public.referral_code_exists(text) TO anon, authenticated;
    END IF;

    IF pg_catalog.to_regclass('public.referral_conversions') IS NOT NULL THEN
        DROP POLICY IF EXISTS "System can insert conversions" ON public.referral_conversions;
        DROP POLICY IF EXISTS "System can update conversions" ON public.referral_conversions;
        UPDATE public.referral_conversions SET referred_user_email = NULL WHERE referred_user_email IS NOT NULL;
    END IF;
END $$;

ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS age_confirmed_at       TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS age_minimum_met        BOOLEAN,
    ADD COLUMN IF NOT EXISTS age_minimum_required   INTEGER,
    ADD COLUMN IF NOT EXISTS consent_policy_version TEXT,
    ADD COLUMN IF NOT EXISTS consent_app_version    TEXT;

DO $$
BEGIN
    ALTER TABLE public.profiles
        ADD CONSTRAINT profiles_age_consent_consistent
        CHECK (
            (age_confirmed_at IS NULL AND age_minimum_met IS NULL)
            OR (age_confirmed_at IS NOT NULL AND age_minimum_met IS TRUE AND age_minimum_required >= 16)
        );
EXCEPTION WHEN duplicate_object THEN
    NULL;
END $$;

-- Drop unused legacy SECURITY DEFINER helper with mutable search_path & DECIMAL(10,2) overflow.
DROP FUNCTION IF EXISTS public.calculate_monthly_spend(uuid);

-- ======================== Part 3: 2026-11-11 & hardened triggers ========================

ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS is_pro BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS pro_tier TEXT,
    ADD COLUMN IF NOT EXISTS pro_activated_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS email TEXT,
    ADD COLUMN IF NOT EXISTS subscription_count_limit INTEGER DEFAULT 5,
    ADD COLUMN IF NOT EXISTS affiliate_code TEXT,
    ADD COLUMN IF NOT EXISTS attributed_at TIMESTAMPTZ;

CREATE OR REPLACE FUNCTION public.protect_pro_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    IF coalesce(auth.role(), '') = 'service_role' OR current_user IN ('postgres', 'supabase_admin') THEN
        RETURN NEW;
    END IF;
    IF TG_OP = 'INSERT' THEN
        NEW.is_pro := false;
        NEW.pro_tier := NULL;
        NEW.pro_activated_at := NULL;
        NEW.subscription_count_limit := 5;
        NEW.affiliate_code := NULL;
        NEW.attributed_at := NULL;
        NEW.email := nullif(auth.email(), '');
        IF NEW.age_confirmed_at IS NOT NULL AND (
            NEW.age_confirmed_at < '2024-01-01T00:00:00Z'::timestamptz
            OR NEW.age_confirmed_at > pg_catalog.now() + interval '1 day'
        ) THEN
            RAISE EXCEPTION 'Invalid age confirmation timestamp' USING ERRCODE = '22023';
        END IF;
    ELSE
        IF NEW.is_pro IS DISTINCT FROM OLD.is_pro
           OR NEW.pro_tier IS DISTINCT FROM OLD.pro_tier
           OR NEW.pro_activated_at IS DISTINCT FROM OLD.pro_activated_at THEN
            RAISE EXCEPTION 'Pro status can only be changed by Pausely' USING ERRCODE = '42501';
        END IF;
        NEW.subscription_count_limit := OLD.subscription_count_limit;
        NEW.affiliate_code := OLD.affiliate_code;
        NEW.attributed_at := OLD.attributed_at;
        NEW.email := coalesce(nullif(auth.email(), ''), OLD.email);

        IF OLD.age_confirmed_at IS NOT NULL THEN
            IF NEW.age_confirmed_at IS NULL
               OR NEW.age_minimum_met IS NOT TRUE
               OR coalesce(NEW.age_minimum_required, 0) < coalesce(OLD.age_minimum_required, 16)
               OR NEW.age_confirmed_at < OLD.age_confirmed_at THEN
                RAISE EXCEPTION 'Age consent record cannot be removed or backdated' USING ERRCODE = '42501';
            END IF;
            NEW.age_confirmed_at := OLD.age_confirmed_at;
        ELSIF NEW.age_confirmed_at IS NOT NULL AND (
            NEW.age_confirmed_at < '2024-01-01T00:00:00Z'::timestamptz
            OR NEW.age_confirmed_at > pg_catalog.now() + interval '1 day'
        ) THEN
            RAISE EXCEPTION 'Invalid age confirmation timestamp' USING ERRCODE = '22023';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.protect_pro_fields() FROM public, anon, authenticated;

DROP TRIGGER IF EXISTS protect_pro_fields ON public.profiles;
CREATE TRIGGER protect_pro_fields
    BEFORE INSERT OR UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.protect_pro_fields();

CREATE OR REPLACE FUNCTION public.protect_referral_stats()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    IF coalesce(auth.role(), '') = 'service_role' OR current_user IN ('postgres', 'supabase_admin') THEN
        RETURN NEW;
    END IF;
    IF TG_OP = 'INSERT' THEN
        NEW.conversions := 0;
        NEW.pending_conversions := 0;
        NEW.total_earnings := 0;
        NEW.is_eligible_for_free_pro := false;
    ELSE
        NEW.code := OLD.code;
        NEW.referrer_user_id := OLD.referrer_user_id;
        NEW.conversions := OLD.conversions;
        NEW.pending_conversions := OLD.pending_conversions;
        NEW.total_earnings := OLD.total_earnings;
        NEW.is_eligible_for_free_pro := OLD.is_eligible_for_free_pro;
    END IF;
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.protect_referral_stats() FROM public, anon, authenticated;

DO $$
BEGIN
    IF pg_catalog.to_regclass('public.referral_codes') IS NOT NULL THEN
        ALTER TABLE public.referral_codes
            ADD COLUMN IF NOT EXISTS conversions INTEGER DEFAULT 0,
            ADD COLUMN IF NOT EXISTS pending_conversions INTEGER DEFAULT 0,
            ADD COLUMN IF NOT EXISTS total_earnings DECIMAL(10, 2) DEFAULT 0,
            ADD COLUMN IF NOT EXISTS is_eligible_for_free_pro BOOLEAN DEFAULT FALSE;
        DROP TRIGGER IF EXISTS protect_referral_stats ON public.referral_codes;
        CREATE TRIGGER protect_referral_stats
            BEFORE INSERT OR UPDATE ON public.referral_codes
            FOR EACH ROW EXECUTE FUNCTION public.protect_referral_stats();
    END IF;
END $$;

CREATE OR REPLACE FUNCTION public.enforce_row_cap()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    owner_column text := TG_ARGV[0];
    max_rows integer := TG_ARGV[1]::integer;
    row_json jsonb := pg_catalog.to_jsonb(NEW);
    owner_id uuid := (row_json ->> owner_column)::uuid;
    row_id text := row_json ->> 'id';
    existing integer;
    same_row boolean := false;
BEGIN
    IF owner_id IS NULL OR coalesce(auth.role(), '') = 'service_role' THEN
        RETURN NEW;
    END IF;
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(TG_TABLE_NAME || ':' || owner_id::text));
    IF row_id IS NOT NULL AND row_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        EXECUTE pg_catalog.format('SELECT EXISTS (SELECT 1 FROM %I.%I WHERE id = $1::uuid AND %I = $2)',
                                  TG_TABLE_SCHEMA, TG_TABLE_NAME, owner_column)
            INTO same_row USING row_id, owner_id;
        IF same_row THEN
            RETURN NEW;
        END IF;
    END IF;
    EXECUTE pg_catalog.format('SELECT count(*) FROM %I.%I WHERE %I = $1', TG_TABLE_SCHEMA, TG_TABLE_NAME, owner_column)
        INTO existing USING owner_id;
    IF existing >= max_rows THEN
        RAISE EXCEPTION 'This account has reached the limit for %', TG_TABLE_NAME USING ERRCODE = '54000';
    END IF;
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.enforce_row_cap() FROM public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.update_updated_at_column()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at = pg_catalog.now();
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.update_updated_at_column() FROM public, anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'public' AND p.proname = 'update_subscription_count') THEN
        EXECUTE $fn$
            CREATE OR REPLACE FUNCTION public.update_subscription_count()
            RETURNS trigger
            LANGUAGE plpgsql
            SET search_path = ''
            AS $body$
            BEGIN
                UPDATE public.profiles
                SET updated_at = pg_catalog.now()
                WHERE id = coalesce(NEW.user_id, OLD.user_id);
                RETURN coalesce(NEW, OLD);
            END;
            $body$
        $fn$;
        REVOKE ALL ON FUNCTION public.update_subscription_count() FROM public, anon, authenticated;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'public' AND p.proname = 'sync_subscription_to_profile') THEN
        EXECUTE $fn$
            CREATE OR REPLACE FUNCTION public.sync_subscription_to_profile()
            RETURNS trigger
            LANGUAGE plpgsql
            SET search_path = ''
            AS $body$
            BEGIN
                UPDATE public.profiles
                SET is_pro = (NEW.status = 'active'),
                    pro_tier = CASE WHEN NEW.status = 'active' THEN NEW.tier ELSE NULL END,
                    updated_at = pg_catalog.now()
                WHERE id = NEW.user_id;
                RETURN NEW;
            END;
            $body$
        $fn$;
        REVOKE ALL ON FUNCTION public.sync_subscription_to_profile() FROM public, anon, authenticated;
    END IF;
END $$;

-- ======================== Part 4: 2026-11-23..27 sync, entitlements & hardening ========================

-- ===== Everyday subscription metadata + precision & size bounds =====
ALTER TABLE public.subscriptions
    ADD COLUMN IF NOT EXISTS notes TEXT,
    ADD COLUMN IF NOT EXISTS payment_method TEXT,
    ADD COLUMN IF NOT EXISTS split_count INTEGER NOT NULL DEFAULT 1;

ALTER TABLE public.subscriptions
    ALTER COLUMN amount TYPE NUMERIC(20, 4);

CREATE INDEX IF NOT EXISTS idx_subscriptions_user_created
    ON public.subscriptions (user_id, created_at DESC);

DO $$
BEGIN
    ALTER TABLE public.subscriptions
        ADD CONSTRAINT subscriptions_split_count_valid
        CHECK (split_count BETWEEN 1 AND 20);
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    ALTER TABLE public.subscriptions
        ADD CONSTRAINT subscriptions_amount_non_negative
        CHECK (amount >= 0);
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    ALTER TABLE public.subscriptions
        ADD CONSTRAINT subscriptions_notify_days_bound
        CHECK (notify_before_days IS NULL OR notify_before_days BETWEEN 0 AND 365);
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    ALTER TABLE public.subscriptions
        ADD CONSTRAINT subscriptions_field_bounds
        CHECK (
            char_length(name) BETWEEN 1 AND 200
            AND (notes IS NULL OR char_length(notes) <= 2000)
            AND (payment_method IS NULL OR char_length(payment_method) <= 120)
            AND (category IS NULL OR char_length(category) <= 80)
            AND (currency IS NULL OR char_length(currency) <= 10)
            AND (billing_frequency IS NULL OR char_length(billing_frequency) <= 32)
            AND (status IS NULL OR char_length(status) <= 32)
        );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'description') THEN
        BEGIN
            ALTER TABLE public.subscriptions ADD CONSTRAINT subscriptions_description_bound CHECK (description IS NULL OR char_length(description) <= 1000);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'logo_url') THEN
        BEGIN
            ALTER TABLE public.subscriptions ADD CONSTRAINT subscriptions_logo_url_bound CHECK (logo_url IS NULL OR char_length(logo_url) <= 500);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'pause_url') THEN
        BEGIN
            ALTER TABLE public.subscriptions ADD CONSTRAINT subscriptions_pause_url_bound CHECK (pause_url IS NULL OR char_length(pause_url) <= 500);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'app_bundle_id') THEN
        BEGIN
            ALTER TABLE public.subscriptions ADD CONSTRAINT subscriptions_app_bundle_id_bound CHECK (app_bundle_id IS NULL OR char_length(app_bundle_id) <= 200);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'website_url') THEN
        BEGIN
            ALTER TABLE public.subscriptions ADD CONSTRAINT subscriptions_website_url_bound CHECK (website_url IS NULL OR char_length(website_url) <= 500);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'ai_usage_insight') THEN
        BEGIN
            ALTER TABLE public.subscriptions ADD CONSTRAINT subscriptions_ai_usage_insight_bound CHECK (ai_usage_insight IS NULL OR char_length(ai_usage_insight) <= 2000);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'ai_recommendation') THEN
        BEGIN
            ALTER TABLE public.subscriptions ADD CONSTRAINT subscriptions_ai_recommendation_bound CHECK (ai_recommendation IS NULL OR char_length(ai_recommendation) <= 2000);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'tags') THEN
        ALTER TABLE public.subscriptions DROP CONSTRAINT IF EXISTS subscriptions_tags_bound;
        ALTER TABLE public.subscriptions
            ADD CONSTRAINT subscriptions_tags_bound
            CHECK (tags IS NULL OR (cardinality(tags) <= 20 AND octet_length(array_to_string(tags, ',')) <= 1024));
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'ai_alternatives') THEN
        BEGIN
            ALTER TABLE public.subscriptions
                ADD CONSTRAINT subscriptions_ai_alternatives_bound
                CHECK (ai_alternatives IS NULL OR octet_length(ai_alternatives::text) <= 4096);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
END $$;

-- ===== Profiles payload size bounds =====
DO $$
BEGIN
    ALTER TABLE public.profiles
        ADD CONSTRAINT profiles_field_bounds
        CHECK (
            (display_name IS NULL OR char_length(display_name) <= 120)
            AND (email IS NULL OR char_length(email) <= 320)
            AND (consent_policy_version IS NULL OR char_length(consent_policy_version) <= 32)
            AND (consent_app_version IS NULL OR char_length(consent_app_version) <= 32)
        );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'profiles' AND column_name = 'full_name') THEN
        BEGIN
            ALTER TABLE public.profiles ADD CONSTRAINT profiles_full_name_bound CHECK (full_name IS NULL OR char_length(full_name) <= 120);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'profiles' AND column_name = 'avatar_url') THEN
        BEGIN
            ALTER TABLE public.profiles ADD CONSTRAINT profiles_avatar_url_bound CHECK (avatar_url IS NULL OR char_length(avatar_url) <= 500);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'profiles' AND column_name = 'affiliate_code') THEN
        BEGIN
            ALTER TABLE public.profiles ADD CONSTRAINT profiles_affiliate_code_bound CHECK (affiliate_code IS NULL OR char_length(affiliate_code) <= 64);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
    IF pg_catalog.to_regclass('public.referral_codes') IS NOT NULL THEN
        BEGIN
            ALTER TABLE public.referral_codes ADD CONSTRAINT referral_codes_code_bound CHECK (char_length(code) BETWEEN 1 AND 64);
        EXCEPTION WHEN duplicate_object THEN NULL;
        END;
    END IF;
END $$;

-- ===== Lifecycle events (multi-device Savings Receipt, price history, kept decisions) =====
CREATE TABLE IF NOT EXISTS public.lifecycle_events (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    subscription_id UUID NOT NULL,
    subscription_name TEXT NOT NULL CHECK (char_length(subscription_name) BETWEEN 1 AND 200),
    kind TEXT NOT NULL CHECK (kind IN (
        'added', 'renewed', 'trialEnded', 'priceChanged',
        'cancelled', 'reactivated', 'deleted', 'kept'
    )),
    occurred_at TIMESTAMPTZ NOT NULL,
    amount NUMERIC(20, 6) NOT NULL CHECK (amount >= 0),
    currency TEXT NOT NULL DEFAULT 'USD',
    frequency TEXT NOT NULL DEFAULT 'monthly',
    previous_amount NUMERIC(20, 6),
    renewal_date TIMESTAMPTZ,
    anchor_date TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.lifecycle_events
    ALTER COLUMN amount TYPE NUMERIC(20, 6),
    ALTER COLUMN previous_amount TYPE NUMERIC(20, 6);

DO $$
BEGIN
    ALTER TABLE public.lifecycle_events
        ADD CONSTRAINT lifecycle_events_field_bounds
        CHECK (
            char_length(currency) BETWEEN 1 AND 10
            AND char_length(frequency) BETWEEN 1 AND 32
            AND (previous_amount IS NULL OR previous_amount >= 0)
        );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

CREATE INDEX IF NOT EXISTS idx_lifecycle_events_user_occurred
    ON public.lifecycle_events (user_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_lifecycle_events_user_sub
    ON public.lifecycle_events (user_id, subscription_id);

ALTER TABLE public.lifecycle_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users manage own lifecycle events" ON public.lifecycle_events;
CREATE POLICY "Users manage own lifecycle events"
    ON public.lifecycle_events FOR ALL TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

CREATE OR REPLACE FUNCTION public.prune_lifecycle_events_retention()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    keep_limit integer := COALESCE(NULLIF(TG_ARGV[0], '')::integer, 2000);
BEGIN
    IF NEW.user_id IS NULL THEN
        RETURN NEW;
    END IF;
    IF EXISTS (
        SELECT 1
        FROM public.lifecycle_events
        WHERE user_id = NEW.user_id
        ORDER BY occurred_at DESC, id DESC
        OFFSET keep_limit
        LIMIT 1
    ) THEN
        DELETE FROM public.lifecycle_events
        WHERE id IN (
            SELECT id
            FROM public.lifecycle_events
            WHERE user_id = NEW.user_id
            ORDER BY occurred_at DESC, id DESC
            OFFSET keep_limit
        );
    END IF;
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.prune_lifecycle_events_retention() FROM public, anon, authenticated;

DROP TRIGGER IF EXISTS prune_lifecycle_events_retention ON public.lifecycle_events;
CREATE TRIGGER prune_lifecycle_events_retention
    AFTER INSERT ON public.lifecycle_events
    FOR EACH ROW EXECUTE FUNCTION public.prune_lifecycle_events_retention('2000');

-- ===== Pause Plans (multi-device rotation schedule + cumulative savings origin) =====
CREATE TABLE IF NOT EXISTS public.pause_plans (
    user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    subscription_ids UUID[] NOT NULL DEFAULT '{}',
    started_on TIMESTAMPTZ NOT NULL,
    savings_since TIMESTAMPTZ,
    ended_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.pause_plans
    ADD COLUMN IF NOT EXISTS ended_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS savings_since TIMESTAMPTZ;

DO $$
BEGIN
    ALTER TABLE public.pause_plans
        ADD CONSTRAINT pause_plans_ids_bound
        CHECK (cardinality(subscription_ids) <= 50);
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

ALTER TABLE public.pause_plans ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users manage own pause plan" ON public.pause_plans;
CREATE POLICY "Users manage own pause plan"
    ON public.pause_plans FOR ALL TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

CREATE OR REPLACE FUNCTION public.preserve_pause_plan_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    IF NEW.updated_at IS NULL THEN
        NEW.updated_at = pg_catalog.now();
    END IF;
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.preserve_pause_plan_updated_at() FROM public, anon, authenticated;

DROP TRIGGER IF EXISTS update_pause_plans_updated_at ON public.pause_plans;
CREATE TRIGGER update_pause_plans_updated_at
    BEFORE UPDATE ON public.pause_plans
    FOR EACH ROW EXECUTE FUNCTION public.preserve_pause_plan_updated_at();

-- ===== Automatic profile creation on new auth.users signup =====
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.profiles (id, email)
    VALUES (NEW.id, NEW.email)
    ON CONFLICT (id) DO NOTHING;
    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM public, anon, authenticated;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

INSERT INTO public.profiles (id, email)
SELECT u.id, u.email
FROM auth.users u
LEFT JOIN public.profiles p ON p.id = u.id
WHERE p.id IS NULL
ON CONFLICT (id) DO NOTHING;

-- ===== Server-side App Store entitlements (ASSN v2 webhook truth + atomic RPC) =====
CREATE TABLE IF NOT EXISTS public.app_store_entitlements (
    original_transaction_id TEXT PRIMARY KEY,
    user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    product_id TEXT NOT NULL,
    status TEXT NOT NULL CHECK (status IN (
        'active', 'trial', 'grace_period', 'billing_retry', 'expired', 'revoked', 'refunded'
    )),
    environment TEXT NOT NULL DEFAULT 'Production' CHECK (environment IN ('Production', 'Sandbox')),
    will_auto_renew BOOLEAN,
    expires_at TIMESTAMPTZ,
    last_notification_type TEXT,
    last_signed_date TIMESTAMPTZ,
    last_event_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.app_store_entitlements
    ADD COLUMN IF NOT EXISTS last_signed_date TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS idx_app_store_entitlements_user_id
    ON public.app_store_entitlements (user_id);
CREATE INDEX IF NOT EXISTS idx_app_store_entitlements_status
    ON public.app_store_entitlements (status);

ALTER TABLE public.app_store_entitlements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.app_store_entitlements FROM anon, authenticated;

DROP POLICY IF EXISTS "No public access to app_store_entitlements" ON public.app_store_entitlements;
CREATE POLICY "No public access to app_store_entitlements"
    ON public.app_store_entitlements FOR ALL
    USING (false);

DROP TRIGGER IF EXISTS update_app_store_entitlements_updated_at ON public.app_store_entitlements;
CREATE TRIGGER update_app_store_entitlements_updated_at
    BEFORE UPDATE ON public.app_store_entitlements
    FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

CREATE OR REPLACE FUNCTION public.upsert_app_store_entitlement(
    p_original_transaction_id text,
    p_user_id uuid,
    p_product_id text,
    p_status text,
    p_environment text,
    p_will_auto_renew boolean,
    p_expires_at timestamptz,
    p_last_notification_type text,
    p_last_signed_date timestamptz
)
RETURNS TABLE (applied boolean, current_status text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_auto_renew boolean;
    v_status text;
BEGIN
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('assn:' || p_original_transaction_id));

    v_auto_renew := CASE
        WHEN p_will_auto_renew IS NOT NULL THEN p_will_auto_renew
        WHEN p_status IN ('refunded', 'revoked', 'expired') THEN false
        ELSE NULL
    END;

    BEGIN
        INSERT INTO public.app_store_entitlements (
            original_transaction_id, user_id, product_id, status, environment,
            will_auto_renew, expires_at, last_notification_type, last_signed_date, last_event_at
        )
        VALUES (
            p_original_transaction_id, p_user_id, p_product_id, p_status, p_environment,
            v_auto_renew, p_expires_at, p_last_notification_type, p_last_signed_date, pg_catalog.now()
        )
        ON CONFLICT (original_transaction_id) DO UPDATE
        SET user_id = coalesce(EXCLUDED.user_id, public.app_store_entitlements.user_id),
            product_id = EXCLUDED.product_id,
            status = EXCLUDED.status,
            environment = EXCLUDED.environment,
            will_auto_renew = coalesce(EXCLUDED.will_auto_renew, public.app_store_entitlements.will_auto_renew),
            expires_at = EXCLUDED.expires_at,
            last_notification_type = EXCLUDED.last_notification_type,
            last_signed_date = EXCLUDED.last_signed_date,
            last_event_at = pg_catalog.now()
        WHERE public.app_store_entitlements.last_signed_date IS NULL
           OR public.app_store_entitlements.last_signed_date < EXCLUDED.last_signed_date
        RETURNING public.app_store_entitlements.status INTO v_status;
    EXCEPTION WHEN foreign_key_violation THEN
        INSERT INTO public.app_store_entitlements (
            original_transaction_id, user_id, product_id, status, environment,
            will_auto_renew, expires_at, last_notification_type, last_signed_date, last_event_at
        )
        VALUES (
            p_original_transaction_id, NULL, p_product_id, p_status, p_environment,
            v_auto_renew, p_expires_at, p_last_notification_type, p_last_signed_date, pg_catalog.now()
        )
        ON CONFLICT (original_transaction_id) DO UPDATE
        SET user_id = public.app_store_entitlements.user_id,
            product_id = EXCLUDED.product_id,
            status = EXCLUDED.status,
            environment = EXCLUDED.environment,
            will_auto_renew = coalesce(EXCLUDED.will_auto_renew, public.app_store_entitlements.will_auto_renew),
            expires_at = EXCLUDED.expires_at,
            last_notification_type = EXCLUDED.last_notification_type,
            last_signed_date = EXCLUDED.last_signed_date,
            last_event_at = pg_catalog.now()
        WHERE public.app_store_entitlements.last_signed_date IS NULL
           OR public.app_store_entitlements.last_signed_date < EXCLUDED.last_signed_date
        RETURNING public.app_store_entitlements.status INTO v_status;
    END;

    IF FOUND THEN
        RETURN QUERY SELECT true, v_status;
    ELSE
        SELECT e.status INTO v_status
        FROM public.app_store_entitlements e
        WHERE e.original_transaction_id = p_original_transaction_id;
        RETURN QUERY SELECT false, v_status;
    END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.upsert_app_store_entitlement(text, uuid, text, text, text, boolean, timestamptz, text, timestamptz) FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.upsert_app_store_entitlement(text, uuid, text, text, text, boolean, timestamptz, text, timestamptz) TO service_role;

-- ===== Persistent server-only Edge Function rate-limit store + atomic RPC =====
CREATE TABLE IF NOT EXISTS public.edge_rate_limits (
    key TEXT PRIMARY KEY CHECK (char_length(key) BETWEEN 1 AND 200),
    window_start TIMESTAMPTZ NOT NULL DEFAULT pg_catalog.now(),
    hit_count INTEGER NOT NULL DEFAULT 1 CHECK (hit_count >= 1)
);

ALTER TABLE public.edge_rate_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.edge_rate_limits FROM anon, authenticated;

DROP POLICY IF EXISTS "No public access to edge_rate_limits" ON public.edge_rate_limits;
CREATE POLICY "No public access to edge_rate_limits"
    ON public.edge_rate_limits FOR ALL
    USING (false);

CREATE OR REPLACE FUNCTION public.consume_rate_limit(
    p_key text,
    p_max_hits integer,
    p_window_seconds integer
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_hits integer;
    v_now timestamptz := pg_catalog.now();
    v_window interval := pg_catalog.make_interval(secs => GREATEST(1, p_window_seconds));
BEGIN
    DELETE FROM public.edge_rate_limits
    WHERE window_start < v_now - GREATEST(interval '24 hours', v_window);

    INSERT INTO public.edge_rate_limits (key, window_start, hit_count)
    VALUES (p_key, v_now, 1)
    ON CONFLICT (key) DO UPDATE
    SET hit_count = CASE
            WHEN public.edge_rate_limits.window_start + v_window <= v_now THEN 1
            ELSE public.edge_rate_limits.hit_count + 1
        END,
        window_start = CASE
            WHEN public.edge_rate_limits.window_start + v_window <= v_now THEN v_now
            ELSE public.edge_rate_limits.window_start
        END
    RETURNING hit_count INTO v_hits;

    RETURN v_hits <= p_max_hits;
END;
$$;
REVOKE ALL ON FUNCTION public.consume_rate_limit(text, integer, integer) FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consume_rate_limit(text, integer, integer) TO service_role;

-- ===== Waitlist index + atomic hourly ceiling RPC =====
DO $$
BEGIN
    IF pg_catalog.to_regclass('public.waitlist') IS NOT NULL THEN
        EXECUTE 'CREATE INDEX IF NOT EXISTS idx_waitlist_created_at ON public.waitlist (created_at DESC)';

        EXECUTE $fn$
            CREATE OR REPLACE FUNCTION public.join_waitlist(
                p_email text,
                p_source text,
                p_max_per_hour integer DEFAULT 200
            )
            RETURNS text
            LANGUAGE plpgsql
            SECURITY DEFINER
            SET search_path = ''
            AS $body$
            DECLARE
                v_recent integer;
            BEGIN
                PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('waitlist:hourly_cap'));
                SELECT pg_catalog.count(*) INTO v_recent
                FROM public.waitlist
                WHERE created_at > pg_catalog.now() - interval '1 hour';

                IF v_recent >= GREATEST(1, p_max_per_hour) THEN
                    RETURN 'rate_limited';
                END IF;

                INSERT INTO public.waitlist (email, source)
                VALUES (p_email, p_source)
                ON CONFLICT (email) DO NOTHING;

                IF FOUND THEN
                    RETURN 'inserted';
                END IF;
                RETURN 'existing';
            END;
            $body$
        $fn$;
        REVOKE ALL ON FUNCTION public.join_waitlist(text, text, integer) FROM public, anon, authenticated;
        GRANT EXECUTE ON FUNCTION public.join_waitlist(text, text, integer) TO service_role;
    END IF;
END $$;

-- ===== In-app account deletion (cascades + explicit cleanup of all user tables) =====
CREATE OR REPLACE FUNCTION public.delete_my_account()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  uid uuid := auth.uid();
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Not signed in' USING ERRCODE = '28000';
  END IF;

  INSERT INTO public.deletion_requests (user_id, source, completed_at, notes)
  VALUES (uid, 'in_app', pg_catalog.now(), 'Deleted from the app');

  IF pg_catalog.to_regclass('public.lifecycle_events') IS NOT NULL THEN
    EXECUTE 'DELETE FROM public.lifecycle_events WHERE user_id = $1' USING uid;
  END IF;

  IF pg_catalog.to_regclass('public.pause_plans') IS NOT NULL THEN
    EXECUTE 'DELETE FROM public.pause_plans WHERE user_id = $1' USING uid;
  END IF;

  IF pg_catalog.to_regclass('public.user_settings') IS NOT NULL THEN
    EXECUTE 'DELETE FROM public.user_settings WHERE user_id = $1' USING uid;
  END IF;

  IF pg_catalog.to_regclass('public.waitlist') IS NOT NULL THEN
    EXECUTE 'DELETE FROM public.waitlist WHERE converted_user_id = $1 OR pg_catalog.lower(email) = pg_catalog.lower((SELECT email FROM auth.users WHERE id = $1))' USING uid;
  END IF;

  DELETE FROM auth.users WHERE id = uid;
END;
$$;

REVOKE ALL ON FUNCTION public.delete_my_account() FROM public;
REVOKE ALL ON FUNCTION public.delete_my_account() FROM anon;
GRANT EXECUTE ON FUNCTION public.delete_my_account() TO authenticated;

-- ===== Row ceilings across user-writable tables =====
DO $$
DECLARE
    item record;
BEGIN
    FOR item IN
        SELECT * FROM (VALUES
            ('subscriptions', 'user_id', 2000),
            ('lifecycle_events', 'user_id', 5000),
            ('referral_codes', 'referrer_user_id', 5),
            ('cancel_difficulty_ratings', 'user_id', 500)
        ) AS caps(table_name, owner_column, max_rows)
    LOOP
        IF pg_catalog.to_regclass('public.' || item.table_name) IS NOT NULL THEN
            EXECUTE pg_catalog.format('DROP TRIGGER IF EXISTS enforce_row_cap ON public.%I', item.table_name);
            EXECUTE pg_catalog.format(
                'CREATE TRIGGER enforce_row_cap BEFORE INSERT ON public.%I FOR EACH ROW EXECUTE FUNCTION public.enforce_row_cap(%L, %L)',
                item.table_name, item.owner_column, item.max_rows);
        END IF;
    END LOOP;
END $$;

-- ===== Scope profiles & subscriptions RLS TO authenticated and revoke unnecessary anon grants =====
DROP POLICY IF EXISTS "Users can view own profile" ON public.profiles;
CREATE POLICY "Users can view own profile" ON public.profiles FOR SELECT TO authenticated USING (auth.uid() = id);
DROP POLICY IF EXISTS "Users can insert own profile" ON public.profiles;
CREATE POLICY "Users can insert own profile" ON public.profiles FOR INSERT TO authenticated WITH CHECK (auth.uid() = id);
DROP POLICY IF EXISTS "Users can update own profile" ON public.profiles;
CREATE POLICY "Users can update own profile" ON public.profiles FOR UPDATE TO authenticated USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users can view own subscriptions" ON public.subscriptions;
CREATE POLICY "Users can view own subscriptions" ON public.subscriptions FOR SELECT TO authenticated USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can insert own subscriptions" ON public.subscriptions;
CREATE POLICY "Users can insert own subscriptions" ON public.subscriptions FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can update own subscriptions" ON public.subscriptions;
CREATE POLICY "Users can update own subscriptions" ON public.subscriptions FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can delete own subscriptions" ON public.subscriptions;
CREATE POLICY "Users can delete own subscriptions" ON public.subscriptions FOR DELETE TO authenticated USING (auth.uid() = user_id);

DO $$
DECLARE
    tbl text;
BEGIN
    FOREACH tbl IN ARRAY ARRAY['profiles', 'subscriptions', 'lifecycle_events', 'pause_plans',
                               'user_settings', 'cancel_difficulty_ratings', 'referral_codes',
                               'referral_conversions']
    LOOP
        IF pg_catalog.to_regclass('public.' || tbl) IS NOT NULL THEN
            EXECUTE pg_catalog.format('REVOKE ALL ON TABLE public.%I FROM anon', tbl);
        END IF;
    END LOOP;
END $$;

-- ===== Close unused tables & views, drop unused Realtime publications =====
DO $$
DECLARE
    unused text;
    pub_table text;
    kind "char";
BEGIN
    FOREACH unused IN ARRAY ARRAY['user_profiles', 'usage_snapshots', 'user_devices', 'ai_insights_log',
                                  'affiliates', 'affiliate_conversions', 'waitlist', 'alternatives',
                                  'tracked_trials', 'orders', 'user_subscriptions',
                                  'active_subscriptions', 'expiring_subscriptions', 'payment_failures',
                                  'profiles_missing_age_consent']
    LOOP
        SELECT c.relkind INTO kind FROM pg_class c WHERE c.oid = pg_catalog.to_regclass('public.' || unused);
        IF kind IS NULL THEN
            CONTINUE;
        END IF;
        EXECUTE pg_catalog.format('REVOKE ALL ON TABLE public.%I FROM anon, authenticated', unused);
        IF kind IN ('r', 'p') THEN
            EXECUTE pg_catalog.format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', unused);
            IF EXISTS (SELECT 1 FROM pg_publication_tables
                       WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = unused) THEN
                BEGIN
                    EXECUTE pg_catalog.format('ALTER PUBLICATION supabase_realtime DROP TABLE public.%I', unused);
                EXCEPTION WHEN insufficient_privilege THEN
                    NULL;
                END;
            END IF;
        END IF;
    END LOOP;

    FOREACH pub_table IN ARRAY ARRAY['subscriptions', 'referral_codes', 'referral_conversions'] LOOP
        IF EXISTS (SELECT 1 FROM pg_publication_tables
                   WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = pub_table) THEN
            BEGIN
                EXECUTE pg_catalog.format('ALTER PUBLICATION supabase_realtime DROP TABLE public.%I', pub_table);
            EXCEPTION WHEN insufficient_privilege THEN
                NULL;
            END;
        END IF;
    END LOOP;
END $$;

-- ======================== Part 5: 2026-12-06 anonymous spending benchmark ========================

-- ===== Anonymous spending benchmark (2026-12-06) =====
-- What people who keep their list in a Pausely account pay a month, as nine cut-off points (the 10th
-- to the 90th percentile, in whole US dollars) and a head count rounded down to ten. Only
-- public.spend_benchmark() reads or writes the snapshot: it works the figures out from the synced
-- lists at most once a day and answers {"people": 0} until 50 accounts qualify. No id and no one
-- person's figure ever leaves it; the app compares the person's own total on their iPhone.
CREATE TABLE IF NOT EXISTS public.spend_benchmark_snapshot (
    id boolean PRIMARY KEY DEFAULT true,
    computed_at timestamptz NOT NULL,
    people integer NOT NULL,
    cuts numeric[],
    CONSTRAINT spend_benchmark_one_row CHECK (id),
    CONSTRAINT spend_benchmark_people_shown CHECK (people = 0 OR (people >= 50 AND people % 10 = 0)),
    CONSTRAINT spend_benchmark_cuts_shape CHECK ((people = 0 AND cuts IS NULL)
                                                 OR (people > 0 AND cardinality(cuts) = 9))
);

ALTER TABLE public.spend_benchmark_snapshot ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.spend_benchmark_snapshot FROM PUBLIC, anon, authenticated;

-- A subscription found through Google's own sign-in (the Gmail API) is Google user data, which
-- Google's Limited Use rules keep out of anything pooled across people (2026-12-13). The app marks such
-- a row; the benchmark below leaves it out. Once marked, a row stays marked: an update cannot clear it.
ALTER TABLE public.subscriptions
    ADD COLUMN IF NOT EXISTS google_user_data boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.keep_google_user_data_mark()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.google_user_data := coalesce(OLD.google_user_data, false) OR coalesce(NEW.google_user_data, false);
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.keep_google_user_data_mark() FROM public, anon, authenticated;

DROP TRIGGER IF EXISTS keep_google_user_data_mark ON public.subscriptions;
CREATE TRIGGER keep_google_user_data_mark
    BEFORE UPDATE ON public.subscriptions
    FOR EACH ROW EXECUTE FUNCTION public.keep_google_user_data_mark();

-- Each account's monthly total mirrors the app: the subscriptions it counts as charging (every status
-- but cancelled and expired, `SubscriptionStatus(saved:)`), each billing cycle's monthly equivalent
-- (`ProvenSubscription.periodsPerYear` / 12; an unknown cycle is monthly, as the app reads it), in US
-- dollars at the app's built-in rates (`CurrencyRates.fallback`, dated 2026-10-26, with the two retired
-- currencies derived the way the app derives them). An account holding a charging subscription in a
-- currency with no rate is left out rather than guessed, and so is an account whose total is zero.
CREATE OR REPLACE FUNCTION public.spend_benchmark()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_held public.spend_benchmark_snapshot%ROWTYPE;
    v_count integer;
    v_points double precision[];
BEGIN
    SELECT * INTO v_held FROM public.spend_benchmark_snapshot WHERE id;
    IF v_held.computed_at IS NULL OR v_held.computed_at <= pg_catalog.now() - interval '24 hours' THEN
        -- One caller works it out. A caller arriving meanwhile gets what is already held, or nothing.
        IF pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtext('spend_benchmark')) THEN
            SELECT * INTO v_held FROM public.spend_benchmark_snapshot WHERE id;
            IF v_held.computed_at IS NULL OR v_held.computed_at <= pg_catalog.now() - interval '24 hours' THEN
                BEGIN
                    WITH rates (code, per_usd) AS (
                        VALUES
                            ('USD', 1), ('EUR', 0.892), ('GBP', 0.748), ('JPY', 156.87), ('CNY', 6.68), ('CAD', 1.4),
                            ('MXN', 18.72), ('BRL', 5), ('ARS', 1528.26), ('CLP', 989.53), ('COP', 3170.49), ('PEN', 3.44),
                            ('UYU', 40.11), ('DOP', 61.33), ('CRC', 455.89), ('GTQ', 7.65), ('HNL', 26.86), ('NIO', 36.8),
                            ('PAB', 1), ('BOB', 11.79), ('PYG', 5765.48), ('VES', 887.3), ('XCD', 2.7), ('TTD', 6.79),
                            ('JMD', 158.84), ('BBD', 2), ('BSD', 1), ('BZD', 2), ('KYD', 0.833), ('BMD', 1), ('GYD', 209.52),
                            ('SRD', 37.6), ('CHF', 0.825), ('SEK', 9.93), ('NOK', 9.32), ('DKK', 6.68), ('PLN', 3.93),
                            ('CZK', 21.71), ('HUF', 326.99), ('RON', 4.78), ('RSD', 104.95), ('ISK', 121.71), ('UAH', 45.27),
                            ('RUB', 80.67), ('BYN', 2.94), ('MDL', 17.95), ('GIP', 0.748), ('ALL', 81.04), ('BAM', 1.74),
                            ('MKD', 54.98), ('GEL', 2.6), ('AZN', 1.7), ('AMD', 361.13), ('AUD', 1.42), ('NZD', 1.75),
                            ('SGD', 1.28), ('HKD', 7.84), ('KRW', 1323.9), ('INR', 95.16), ('IDR', 18090.29), ('MYR', 4.09),
                            ('THB', 33.76), ('PHP', 63.68), ('VND', 25829.65), ('TWD', 32.6), ('PKR', 276.94),
                            ('BDT', 123.5), ('LKR', 332.17), ('NPR', 152.24), ('MMK', 2098.94), ('KHR', 4103.95),
                            ('LAK', 22334.49), ('MOP', 8.08), ('BND', 1.28), ('PGK', 4.47), ('FJD', 2.23), ('WST', 2.73),
                            ('TOP', 2.38), ('VUV', 118.8), ('SBD', 7.96), ('MVR', 15.44), ('BTN', 95.15), ('MNT', 3578.92),
                            ('KZT', 452.62), ('KGS', 87.49), ('TJS', 9.22), ('UZS', 11858.35), ('AFN', 64.83), ('AED', 3.67),
                            ('SAR', 3.75), ('QAR', 3.64), ('KWD', 0.31), ('BHD', 0.376), ('OMR', 0.384), ('ILS', 3.11),
                            ('JOD', 0.709), ('LBP', 89500), ('EGP', 55.68), ('ZAR', 16.6), ('NGN', 1334.3), ('KES', 129.87),
                            ('GHS', 11.62), ('MAD', 9.82), ('TND', 3), ('DZD', 134.92), ('ETB', 161.78), ('TZS', 2649.57),
                            ('UGX', 4336.26), ('ZMW', 20.27), ('BWP', 13.76), ('MUR', 47.16), ('SCR', 14.44),
                            ('XOF', 585.24), ('XAF', 585.24), ('ERN', 15), ('SZL', 16.6), ('LSL', 16.6), ('NAD', 16.6),
                            ('MZN', 63.65), ('MWK', 1733.69), ('RWF', 1475.49), ('SLE', 22.97), ('SOS', 571.48),
                            ('SDG', 458.56), ('TMT', 3.5), ('IRR', 1667724.81), ('IQD', 1517.28), ('YER', 236.23),
                            ('SYP', 121.75), ('TRY', 49.79)
                    ),
                    every_rate AS (
                        SELECT code, per_usd FROM rates
                        UNION ALL SELECT 'BGN', per_usd * 1.95583 FROM rates WHERE code = 'EUR'
                        UNION ALL SELECT 'SLL', per_usd * 1000 FROM rates WHERE code = 'SLE'
                    ),
                    charging AS (
                        SELECT s.user_id,
                               s.amount * CASE s.billing_frequency
                                              WHEN 'weekly' THEN 52 WHEN 'biweekly' THEN 26 WHEN 'quarterly' THEN 4
                                              WHEN 'semiannual' THEN 2 WHEN 'yearly' THEN 1 ELSE 12
                                          END / 12.0 AS monthly,
                               r.per_usd
                        FROM public.subscriptions s
                        LEFT JOIN every_rate r ON r.code = pg_catalog.upper(pg_catalog.btrim(s.currency, E' \t\r\n'))
                        WHERE s.status IS DISTINCT FROM 'cancelled' AND s.status IS DISTINCT FROM 'expired'
                          AND NOT s.google_user_data
                    ),
                    accounts AS (
                        SELECT c.user_id, pg_catalog.sum(c.monthly / c.per_usd) AS usd
                        FROM charging c
                        GROUP BY c.user_id
                        HAVING pg_catalog.bool_and(c.per_usd IS NOT NULL OR c.monthly = 0)
                    )
                    SELECT pg_catalog.count(*)::integer,
                           pg_catalog.percentile_cont(ARRAY[0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9]::double precision[])
                               WITHIN GROUP (ORDER BY a.usd::double precision)
                    INTO v_count, v_points
                    FROM accounts a
                    WHERE a.usd > 0;

                    INSERT INTO public.spend_benchmark_snapshot (id, computed_at, people, cuts)
                    VALUES (true, pg_catalog.now(),
                            CASE WHEN v_count >= 50 THEN v_count / 10 * 10 ELSE 0 END,
                            CASE WHEN v_count >= 50 THEN
                                ARRAY(SELECT pg_catalog.round(u.point::numeric)
                                      FROM pg_catalog.unnest(v_points) WITH ORDINALITY AS u(point, position)
                                      ORDER BY u.position)
                            END)
                    ON CONFLICT (id) DO UPDATE
                        SET computed_at = EXCLUDED.computed_at, people = EXCLUDED.people, cuts = EXCLUDED.cuts
                    RETURNING * INTO v_held;
                EXCEPTION WHEN read_only_sql_transaction THEN
                    NULL;  -- asked through a read-only request (a GET): answer with what is held
                END;
            END IF;
        END IF;
    END IF;

    IF v_held.people IS NULL OR v_held.people < 50 THEN
        RETURN pg_catalog.jsonb_build_object('people', 0);
    END IF;
    RETURN pg_catalog.jsonb_build_object(
        'people', v_held.people,
        'cuts', pg_catalog.to_jsonb(v_held.cuts),
        'as_of', pg_catalog.to_char(v_held.computed_at AT TIME ZONE 'UTC', 'YYYY-MM-DD'));
END;
$$;
REVOKE ALL ON FUNCTION public.spend_benchmark() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.spend_benchmark() TO anon, authenticated;

NOTIFY pgrst, 'reload schema';

COMMIT;

-- ======================== Checklist ========================
SELECT item AS "check", CASE WHEN passed THEN 'ok' ELSE 'NOT OK' END AS result
FROM (VALUES
    (1, 'Pro can only be granted by Pausely',
        EXISTS (SELECT 1 FROM pg_trigger
                WHERE tgrelid = 'public.profiles'::regclass AND tgname = 'protect_pro_fields' AND NOT tgisinternal)),
    (2, 'Affiliate records are closed to the app',
        coalesce(NOT has_table_privilege('anon', to_regclass('public.affiliates')::oid, 'SELECT'), true)
        AND coalesce(NOT has_table_privilege('authenticated', to_regclass('public.affiliates')::oid, 'SELECT'), true)),
    (3, 'Referral codes have no public listing',
        NOT EXISTS (SELECT 1 FROM pg_policies
                    WHERE schemaname = 'public' AND tablename = 'referral_codes'
                      AND policyname = 'Anyone can view referral codes for validation')),
    (4, 'The legacy monthly-spend function is removed',
        NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                    WHERE n.nspname = 'public' AND p.proname = 'calculate_monthly_spend')),
    (5, 'The waitlist takes sign-ups only through its function',
        coalesce(NOT has_table_privilege('anon', to_regclass('public.waitlist')::oid, 'INSERT'), true)),
    (6, 'Account deletion is installed',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                WHERE n.nspname = 'public' AND p.proname = 'delete_my_account')),
    (7, 'Row limits and lifecycle retention are in place',
        EXISTS (SELECT 1 FROM pg_trigger
                WHERE tgrelid = 'public.subscriptions'::regclass AND tgname = 'enforce_row_cap' AND NOT tgisinternal)
        AND EXISTS (SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.lifecycle_events'::regclass AND tgname = 'enforce_row_cap' AND NOT tgisinternal)
        AND EXISTS (SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.lifecycle_events'::regclass AND tgname = 'prune_lifecycle_events_retention' AND NOT tgisinternal)),
    (8, 'One difficulty rating per person per service',
        EXISTS (SELECT 1 FROM pg_indexes
                WHERE schemaname = 'public' AND indexname = 'cancel_difficulty_one_per_user')),
    (9, 'The earlier payment tables and compliance views are closed to the app',
        NOT EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                    WHERE n.nspname = 'public'
                      AND c.relname IN ('orders', 'user_subscriptions', 'active_subscriptions',
                                        'expiring_subscriptions', 'payment_failures', 'profiles_missing_age_consent')
                      AND (has_table_privilege('anon', c.oid, 'SELECT')
                           OR has_table_privilege('authenticated', c.oid, 'SELECT')))),
    (10, 'Lifecycle events and pause plans tables (with savings_since) are installed',
        to_regclass('public.lifecycle_events') IS NOT NULL
        AND to_regclass('public.pause_plans') IS NOT NULL
        AND EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema = 'public' AND table_name = 'pause_plans' AND column_name = 'savings_since')),
    (11, 'App Store entitlements table and atomic RPC are server-only',
        to_regclass('public.app_store_entitlements') IS NOT NULL
        AND NOT has_table_privilege('anon', 'public.app_store_entitlements'::regclass, 'SELECT')
        AND NOT has_table_privilege('authenticated', 'public.app_store_entitlements'::regclass, 'SELECT')
        AND EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                    WHERE n.nspname = 'public' AND p.proname = 'upsert_app_store_entitlement'
                      AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
                      AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE'))),
    (12, 'Unused alternatives table is closed to the app',
        coalesce(NOT has_table_privilege('anon', to_regclass('public.alternatives')::oid, 'SELECT'), true)
        AND coalesce(NOT has_table_privilege('authenticated', to_regclass('public.alternatives')::oid, 'SELECT'), true)),
    (13, 'New auth users automatically receive a profile row',
        EXISTS (SELECT 1 FROM pg_trigger
                WHERE tgrelid = 'auth.users'::regclass AND tgname = 'on_auth_user_created' AND NOT tgisinternal)),
    (14, 'Edge rate-limit table and RPC are server-only',
        to_regclass('public.edge_rate_limits') IS NOT NULL
        AND NOT has_table_privilege('anon', 'public.edge_rate_limits'::regclass, 'SELECT')
        AND NOT has_table_privilege('authenticated', 'public.edge_rate_limits'::regclass, 'SELECT')
        AND EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                    WHERE n.nspname = 'public' AND p.proname = 'consume_rate_limit'
                      AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
                      AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE'))),
    (15, 'The spending benchmark snapshot is closed to the app (read only through its function)',
        to_regclass('public.spend_benchmark_snapshot') IS NOT NULL
        AND (SELECT relrowsecurity FROM pg_class WHERE oid = to_regclass('public.spend_benchmark_snapshot'))
        AND NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'spend_benchmark_snapshot')
        AND NOT has_table_privilege('anon', 'public.spend_benchmark_snapshot'::regclass, 'SELECT, INSERT, UPDATE, DELETE')
        AND NOT has_table_privilege('authenticated', 'public.spend_benchmark_snapshot'::regclass, 'SELECT, INSERT, UPDATE, DELETE')),
    (16, 'The spending benchmark function runs as its owner with an empty search path, for visitors and signed-in people only',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                WHERE n.nspname = 'public' AND p.proname = 'spend_benchmark' AND p.prosecdef
                  AND 'search_path=""' = ANY (p.proconfig)
                  AND p.proacl IS NOT NULL
                  AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')
                  AND has_function_privilege('anon', p.oid, 'EXECUTE')
                  AND has_function_privilege('authenticated', p.oid, 'EXECUTE'))),
    (17, 'Subscriptions found through Google''s Gmail API are marked, the mark cannot be cleared, and the benchmark leaves them out',
        EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema = 'public' AND table_name = 'subscriptions' AND column_name = 'google_user_data'
                  AND is_nullable = 'NO' AND column_default = 'false')
        AND EXISTS (SELECT 1 FROM pg_trigger
                    WHERE tgrelid = 'public.subscriptions'::regclass AND tgname = 'keep_google_user_data_mark' AND NOT tgisinternal)
        AND EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                    WHERE n.nspname = 'public' AND p.proname = 'spend_benchmark'
                      AND p.prosrc LIKE '%NOT s.google_user_data%'))
) AS checks(position, item, passed)
UNION ALL
SELECT 'Accounts marked Pro in the database: ' || count(*) FILTER (WHERE is_pro),
       'review: each should be one you granted'
FROM public.profiles;
