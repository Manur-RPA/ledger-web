-- PHASE 3. New reasons to post. Postgres can't use a new enum value in the transaction that adds it, so these have their own file.
alter type public.journal_source add value 'invoice';
alter type public.journal_source add value 'sales_credit';
alter type public.journal_source add value 'bill';
alter type public.journal_source add value 'supplier_credit';
alter type public.journal_source add value 'expense';
alter type public.journal_source add value 'opening_item';
alter type public.journal_source add value 'payment';
alter type public.journal_source add value 'refund';
alter type public.journal_source add value 'write_off';
alter type public.journal_source add value 'allocation';
