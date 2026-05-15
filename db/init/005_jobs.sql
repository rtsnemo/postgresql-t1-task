select cron.schedule(
    'add-pending-operation-every-5-seconds',
    '5 seconds',
    'select add_random_operation(0);'
);

select cron.schedule(
    'process-pending-operations-every-3-seconds',
    '3 seconds',
    'select process_pending_operations();'
);

select cron.schedule(
    'ensure-future-operation-partitions-daily',
    '0 0 * * *',
    'select ensure_operations_partitions(date_trunc(''month'', current_date)::date, 6);'
);