create table if not exists operation_guid_registry
(
    operation_guid uuid primary key,
    created_at timestamptz not null default now()
);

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