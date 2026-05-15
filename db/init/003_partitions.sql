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