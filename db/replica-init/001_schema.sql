create extension if not exists pgcrypto;

create table if not exists operations
(
    operation_date timestamptz not null,
    id bigint not null,
    amount numeric(18, 2) not null,
    state smallint not null,
    operation_guid uuid not null,
    message jsonb not null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),

    constraint operations_pk primary key (operation_date, operation_guid),
    constraint operations_state_check check (state in (0, 1)),
    constraint operations_amount_check check (amount >= 0),
    constraint operations_message_account_check check (message ? 'accountNumber'),
    constraint operations_message_client_check check (message ? 'clientId'),
    constraint operations_message_type_check check (message ? 'operationType'),
    constraint operations_message_operation_type_check check (message ->> 'operationType' in ('online', 'offline'))
)
partition by range (operation_date);

create or replace function create_monthly_operations_partition(
    p_month date
)
returns void
language plpgsql
as $$
declare
    v_partition_start date;
    v_partition_end date;
    v_partition_name text;
begin
    v_partition_start := date_trunc('month', p_month)::date;
    v_partition_end := (v_partition_start + interval '1 month')::date;
    v_partition_name := 'operations_' || to_char(v_partition_start, 'yyyy_mm');

    execute format(
        'create table if not exists %I partition of operations for values from (%L) to (%L)',
        v_partition_name,
        v_partition_start,
        v_partition_end
    );
end;
$$;

create or replace function ensure_operations_partitions(
    p_start_month date,
    p_months_count integer
)
returns void
language plpgsql
as $$
declare
    i integer;
    v_month date;
begin
    if p_months_count <= 0 then
        raise exception 'Months count must be greater than zero';
    end if;

    for i in 0..p_months_count - 1 loop
        v_month := (date_trunc('month', p_start_month)::date + (i || ' month')::interval)::date;

        perform create_monthly_operations_partition(v_month);
    end loop;
end;
$$;

select ensure_operations_partitions('2026-01-01', 4);

create table if not exists operations_default
partition of operations
default;

create index if not exists ix_operations_state_id
on operations (state, id);

create index if not exists ix_operations_operation_date
on operations (operation_date);

create index if not exists ix_operations_client_id
on operations (((message ->> 'clientId')::bigint));

create index if not exists ix_operations_operation_type
on operations ((message ->> 'operationType'));

create index if not exists ix_operations_state_date
on operations (state, operation_date);