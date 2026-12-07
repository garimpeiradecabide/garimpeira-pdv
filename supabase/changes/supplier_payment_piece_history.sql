-- Applied to Supabase project gcyuvbakxswkjcyqscth
-- Migration names: supplier_payment_piece_history, restrict_supplier_payment_history_rpc_access
-- Records the exact piece-level repasse allocations included in each supplier payment.
-- Historical payments are backfilled FIFO by sale close date; the existing records were audited
-- and each payment matched complete sold-piece repasses exactly.

create table if not exists public.supplier_payment_items (
  id uuid primary key default gen_random_uuid(),
  supplier_payment_id uuid not null references public.supplier_payments(id) on delete cascade,
  bag_item_id uuid not null references public.bag_items(id) on delete restrict,
  description_snapshot text not null,
  acquisition_type_snapshot text not null,
  cost_snapshot numeric(12,2) not null default 0,
  repasse_amount numeric(12,2) not null,
  allocated_amount numeric(12,2) not null,
  created_at timestamptz not null default now(),
  constraint supplier_payment_items_positive_amount check (allocated_amount > 0 and repasse_amount > 0),
  constraint supplier_payment_items_allocation_limit check (allocated_amount <= repasse_amount),
  constraint supplier_payment_items_unique_piece_per_payment unique (supplier_payment_id, bag_item_id)
);

alter table public.supplier_payment_items enable row level security;
drop policy if exists supplier_payment_items_staff_all on public.supplier_payment_items;
create policy supplier_payment_items_staff_all
  on public.supplier_payment_items
  for all
  to authenticated
  using ((select public.is_staff()))
  with check ((select public.is_staff()));
grant select, insert, update, delete on public.supplier_payment_items to authenticated;

with item_due as (
  select
    coalesce(bi.supplier_id_snapshot,p.supplier_id) as supplier_id,
    bi.id as bag_item_id,
    bi.description_snapshot,
    coalesce(bi.acquisition_type_snapshot,p.acquisition_type) as acquisition_type_snapshot,
    coalesce(bi.cost_snapshot,p.cost,0)::numeric(12,2) as cost_snapshot,
    case coalesce(bi.acquisition_type_snapshot,p.acquisition_type)
      when 'consignment' then coalesce(bi.cost_snapshot,p.cost,0)
      when 'commission' then round(coalesce(bi.cost_snapshot,p.cost,0)*0.60,2)
      else 0
    end::numeric(12,2) as repasse_amount,
    b.closed_at,
    bi.added_at
  from public.bag_items bi
  join public.bags b on b.id=bi.bag_id
  join public.products p on p.id=bi.product_id
  where bi.status='sold' and b.status='closed'
),
item_intervals as (
  select *,
    sum(repasse_amount) over(partition by supplier_id order by closed_at,added_at,bag_item_id rows unbounded preceding)-repasse_amount as item_start,
    sum(repasse_amount) over(partition by supplier_id order by closed_at,added_at,bag_item_id rows unbounded preceding) as item_end
  from item_due
  where repasse_amount>0
),
pay_intervals as (
  select sp.*,
    sum(amount) over(partition by supplier_id order by paid_at,created_at,id rows unbounded preceding)-amount as pay_start,
    sum(amount) over(partition by supplier_id order by paid_at,created_at,id rows unbounded preceding) as pay_end
  from public.supplier_payments sp
),
historical_allocations as (
  select
    p.id as supplier_payment_id,
    i.bag_item_id,
    i.description_snapshot,
    i.acquisition_type_snapshot,
    i.cost_snapshot,
    i.repasse_amount,
    round(greatest(least(p.pay_end,i.item_end)-greatest(p.pay_start,i.item_start),0),2)::numeric(12,2) as allocated_amount
  from pay_intervals p
  join item_intervals i
    on i.supplier_id=p.supplier_id
   and p.pay_end>i.item_start
   and p.pay_start<i.item_end
)
insert into public.supplier_payment_items
  (supplier_payment_id,bag_item_id,description_snapshot,acquisition_type_snapshot,cost_snapshot,repasse_amount,allocated_amount)
select supplier_payment_id,bag_item_id,description_snapshot,acquisition_type_snapshot,cost_snapshot,repasse_amount,allocated_amount
from historical_allocations
where allocated_amount>0
on conflict (supplier_payment_id,bag_item_id) do nothing;

create or replace function public.admin_register_supplier_payment(
  p_supplier_id uuid,
  p_amount numeric,
  p_paid_at timestamp with time zone default now(),
  p_description text default null
)
returns table(payment_id uuid, remaining_due numeric)
language plpgsql
set search_path to ''
as $function$
declare
  v_owed numeric(12,2);
  v_paid numeric(12,2);
  v_id uuid;
  v_remaining numeric(12,2);
  v_open numeric(12,2);
  v_allocated numeric(12,2);
  v_item record;
begin
  if not public.is_staff() then
    raise exception 'Apenas a administração pode registrar pagamentos às fornecedoras.';
  end if;
  if p_amount is null or p_amount<=0 then
    raise exception 'Informe um valor maior que zero.';
  end if;

  perform 1 from public.suppliers where id=p_supplier_id for update;
  if not found then
    raise exception 'Fornecedora não encontrada.';
  end if;

  select coalesce(sum(
    case coalesce(bi.acquisition_type_snapshot,p.acquisition_type)
      when 'consignment' then coalesce(bi.cost_snapshot,p.cost)
      when 'commission' then round(coalesce(bi.cost_snapshot,p.cost)*0.60,2)
      else 0
    end
  ),0)
  into v_owed
  from public.bag_items bi
  join public.bags b on b.id=bi.bag_id
  join public.products p on p.id=bi.product_id
  where bi.status='sold' and b.status='closed'
    and coalesce(bi.supplier_id_snapshot,p.supplier_id)=p_supplier_id;

  select coalesce(sum(amount),0) into v_paid
  from public.supplier_payments where supplier_id=p_supplier_id;

  if round(p_amount,2)>round(greatest(v_owed-v_paid,0),2) then
    raise exception 'O pagamento informado é maior que o saldo devido à fornecedora (%).',greatest(v_owed-v_paid,0);
  end if;

  insert into public.supplier_payments(supplier_id,amount,description,paid_at)
  values(p_supplier_id,round(p_amount,2),nullif(trim(coalesce(p_description,'')),''),coalesce(p_paid_at,now()))
  returning id into v_id;

  v_remaining:=round(p_amount,2);

  for v_item in
    select
      bi.id as bag_item_id,
      bi.description_snapshot,
      coalesce(bi.acquisition_type_snapshot,p.acquisition_type) as acquisition_type_snapshot,
      coalesce(bi.cost_snapshot,p.cost,0)::numeric(12,2) as cost_snapshot,
      case coalesce(bi.acquisition_type_snapshot,p.acquisition_type)
        when 'consignment' then coalesce(bi.cost_snapshot,p.cost,0)
        when 'commission' then round(coalesce(bi.cost_snapshot,p.cost,0)*0.60,2)
        else 0
      end::numeric(12,2) as repasse_amount,
      coalesce((
        select sum(spi.allocated_amount)
        from public.supplier_payment_items spi
        where spi.bag_item_id=bi.id
      ),0)::numeric(12,2) as allocated_before
    from public.bag_items bi
    join public.bags b on b.id=bi.bag_id
    join public.products p on p.id=bi.product_id
    where bi.status='sold' and b.status='closed'
      and coalesce(bi.supplier_id_snapshot,p.supplier_id)=p_supplier_id
      and case coalesce(bi.acquisition_type_snapshot,p.acquisition_type)
        when 'consignment' then coalesce(bi.cost_snapshot,p.cost,0)
        when 'commission' then round(coalesce(bi.cost_snapshot,p.cost,0)*0.60,2)
        else 0
      end > coalesce((
        select sum(spi.allocated_amount)
        from public.supplier_payment_items spi
        where spi.bag_item_id=bi.id
      ),0)
    order by b.closed_at,bi.added_at,bi.id
    for update of bi
  loop
    exit when v_remaining<=0;
    v_open:=round(v_item.repasse_amount-v_item.allocated_before,2);
    if v_open<=0 then
      continue;
    end if;
    v_allocated:=least(v_remaining,v_open);
    insert into public.supplier_payment_items(
      supplier_payment_id,bag_item_id,description_snapshot,acquisition_type_snapshot,
      cost_snapshot,repasse_amount,allocated_amount
    ) values (
      v_id,v_item.bag_item_id,coalesce(v_item.description_snapshot,'Peça'),
      v_item.acquisition_type_snapshot,v_item.cost_snapshot,v_item.repasse_amount,v_allocated
    );
    v_remaining:=round(v_remaining-v_allocated,2);
  end loop;

  if v_remaining>0 then
    raise exception 'Não foi possível vincular todo o pagamento às peças vendidas. Nenhum pagamento foi gravado.';
  end if;

  return query select v_id,greatest(v_owed-v_paid-round(p_amount,2),0);
end;
$function$;

create or replace function public.admin_get_supplier_payment_items()
returns table(
  payment_id uuid,
  supplier_id uuid,
  bag_item_id uuid,
  description_snapshot text,
  acquisition_type_snapshot text,
  cost_snapshot numeric,
  repasse_amount numeric,
  allocated_amount numeric
)
language sql
stable
set search_path to ''
as $function$
  select
    spi.supplier_payment_id,
    sp.supplier_id,
    spi.bag_item_id,
    spi.description_snapshot,
    spi.acquisition_type_snapshot,
    spi.cost_snapshot,
    spi.repasse_amount,
    spi.allocated_amount
  from public.supplier_payment_items spi
  join public.supplier_payments sp on sp.id=spi.supplier_payment_id
  where public.is_staff()
  order by sp.paid_at desc,spi.created_at,spi.id
$function$;

revoke all on function public.admin_get_supplier_payment_items() from public, anon;
grant execute on function public.admin_get_supplier_payment_items() to authenticated;
