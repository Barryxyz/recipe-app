-- F0.6: Edge Functions (service role) read and clear app.released_subscriptions when a
-- subscription moves to a new account (verify-subscription → claim / forgetReleased). The table
-- was created after the schema-wide service_role grant, so it had none and every claim failed
-- with "permission denied" (found 2026-12-09).
grant select, insert, update, delete on app.released_subscriptions to service_role;
