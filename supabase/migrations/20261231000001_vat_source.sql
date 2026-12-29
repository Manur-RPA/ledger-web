-- PHASE 5. A new reason to post, in its own file because Postgres can't use a new enum value in the transaction that adds it.
alter type public.journal_source add value 'vat_adjustment';
