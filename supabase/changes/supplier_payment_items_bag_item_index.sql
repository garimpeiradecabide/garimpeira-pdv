-- Applied to Supabase project gcyuvbakxswkjcyqscth
-- Migration name: index_supplier_payment_item_bag_item
create index if not exists idx_supplier_payment_items_bag_item_id on public.supplier_payment_items(bag_item_id);
