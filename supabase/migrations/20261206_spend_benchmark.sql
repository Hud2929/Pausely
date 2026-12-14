-- Anonymous spending benchmark (2026-12-06).
-- Mirrors Part 5 of supabase/APPLY_2026-12-06.sql so fresh migrations and APPLY converge identically.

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
