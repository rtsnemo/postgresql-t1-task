#!/bin/bash
set -e

until PGPASSWORD=app_password psql -h postgres_primary -U app_user -d t1_task_db -c "select 1;" >/dev/null 2>&1; do
    echo "Waiting for primary database..."
    sleep 2
done

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    create subscription t1_operations_subscription
    connection 'host=postgres_primary port=5432 dbname=t1_task_db user=replicator password=replicator_password'
    publication t1_operations_publication
    with (
        copy_data = true,
        create_slot = true,
        enabled = true
    );
EOSQL