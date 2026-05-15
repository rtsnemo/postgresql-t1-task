create materialized view if not exists client_operation_totals_mv
as
select
    (message ->> 'clientId')::bigint as client_id,
    message ->> 'operationType' as operation_type,
    sum(amount) as total_amount,
    count(*) as operations_count,
    max(updated_at) as last_operation_updated_at
from operations
where state = 1
group by
    (message ->> 'clientId')::bigint,
    message ->> 'operationType'
with no data;

create or replace function refresh_client_operation_totals()
returns void
language plpgsql
as $$
begin
    refresh materialized view client_operation_totals_mv;
end;
$$;

create or replace function add_operation(
    p_operation_date timestamptz,
    p_id bigint,
    p_amount numeric,
    p_state smallint,
    p_operation_guid uuid,
    p_account_number text,
    p_client_id bigint,
    p_operation_type text
)
returns void
language plpgsql
as $$
begin
    insert into operation_guid_registry (operation_guid)
    values (p_operation_guid);

    insert into operations
    (
        operation_date,
        id,
        amount,
        state,
        operation_guid,
        message
    )
    values
    (
        p_operation_date,
        p_id,
        p_amount,
        p_state,
        p_operation_guid,
        jsonb_build_object(
            'accountNumber', p_account_number,
            'clientId', p_client_id,
            'operationType', p_operation_type
        )
    );
end;
$$;

create or replace function add_random_operation(
    p_state integer default 0
)
returns void
language plpgsql
as $$
declare
    v_operation_date timestamptz;
    v_id bigint;
    v_amount numeric(18, 2);
    v_operation_guid uuid;
    v_account_number text;
    v_client_id bigint;
    v_operation_type text;
begin
    v_operation_date :=
        timestamp '2026-01-01'
        + random() * (timestamp '2026-05-01' - timestamp '2026-01-01');

    v_id := floor(random() * 1000000 + 1)::bigint;

    v_amount := round((random() * 10000 + 1)::numeric, 2);

    v_operation_guid := gen_random_uuid();

    v_account_number :=
        'UA' || lpad(floor(random() * 100000000000000000)::text, 18, '0');

    v_client_id := floor(random() * 10000 + 1)::bigint;

    v_operation_type :=
        case
            when random() < 0.5 then 'online'
            else 'offline'
        end;

    perform add_operation(
        v_operation_date,
        v_id,
        v_amount,
        p_state::smallint,
        v_operation_guid,
        v_account_number,
        v_client_id,
        v_operation_type
    );
end;
$$;

create or replace function generate_operations(
    p_rows_count integer
)
returns void
language plpgsql
as $$
declare
    i integer;
begin
    if p_rows_count <= 0 then
        raise exception 'Rows count must be greater than zero';
    end if;

    for i in 1..p_rows_count loop
        perform add_random_operation(
            case
                when random() < 0.7 then 1
                else 0
            end
        );
    end loop;

    perform refresh_client_operation_totals();
end;
$$;

create or replace function process_pending_operations()
returns integer
language plpgsql
as $$
declare
    v_second integer;
    v_updated_count integer;
begin
    v_second := extract(second from clock_timestamp())::integer;

    update operations
    set
        state = 1,
        updated_at = now()
    where
        state = 0
        and abs(id) % 2 = v_second % 2;

    get diagnostics v_updated_count = row_count;

    if v_updated_count > 0 then
        perform refresh_client_operation_totals();
    end if;

    return v_updated_count;
end;
$$;