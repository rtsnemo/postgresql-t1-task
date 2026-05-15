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

create unique index if not exists ux_client_operation_totals_mv_client_type
on client_operation_totals_mv (client_id, operation_type);