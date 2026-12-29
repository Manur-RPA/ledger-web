-- PHASE 4. New reasons to post, in their own file because Postgres can't use a new enum value in the transaction that adds it.
alter type public.journal_source add value 'bank';
alter type public.journal_source add value 'transfer';
