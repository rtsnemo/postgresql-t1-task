# PostgreSQL T1 Test Task

## Overview

This project implements a PostgreSQL-based solution for a test task focused on partitioning, JSONB, scheduled jobs, materialized views, and logical replication.

The main table `operations` represents the `T1` table from the task requirements.

The solution includes:

- range-partitioned table by operation date;
- JSONB payload with account number, client id and operation type;
- test data generation using PostgreSQL functions;
- global operation GUID uniqueness;
- scheduled jobs using `pg_cron`;
- materialized view with aggregated totals;
- logical replication to another PostgreSQL instance.

---

## Tech Stack

- PostgreSQL 16
- pg_cron
- pgcrypto
- Docker Compose
- Logical Replication

---

## Project Structure

```text
postgres-t1-task/
│
├── docker-compose.yml
├── Dockerfile.postgres
├── README.md
│
└── db/
    ├── init/
    │   ├── 001_extensions.sql
    │   ├── 002_schema.sql
    │   ├── 003_partitions.sql
    │   ├── 004_functions.sql
    │   ├── 005_jobs.sql
    │   ├── 006_indexes.sql
    │   └── 007_replication_publication.sql
    │
    └── replica-init/
        ├── 001_schema.sql
        └── 002_create_subscription.sh
```

---

## Architecture

The project starts two PostgreSQL instances:

```text
postgres_t1_primary  -> main database
postgres_t1_replica  -> logical replication subscriber
```

The primary database contains the main business logic:

- data generation;
- scheduled inserts;
- scheduled processing of pending operations;
- materialized view refresh;
- publication for replication.

The replica database contains a compatible table structure and subscribes to the primary publication.

---

## Main Table

The main table is `operations`.

It contains the following fields:

| Column | Type | Description |
|---|---|---|
| `operation_date` | `timestamptz` | Operation date |
| `id` | `bigint` | Operation id |
| `amount` | `numeric(18,2)` | Operation amount |
| `state` | `smallint` | Operation state: `0` pending, `1` processed |
| `operation_guid` | `uuid` | Unique operation GUID |
| `message` | `jsonb` | Operation payload |
| `created_at` | `timestamptz` | Row creation timestamp |
| `updated_at` | `timestamptz` | Row update timestamp |

The `message` JSONB field contains:

```json
{
  "accountNumber": "UA000000000000000001",
  "clientId": 777,
  "operationType": "online"
}
```

`operationType` can be either:

```text
online
offline
```

---

## Partitioning

The `operations` table is partitioned by range using the `operation_date` field.

Partition management is automated through functions:

```sql
create_monthly_operations_partition(p_month date)
ensure_operations_partitions(p_start_month date, p_months_count integer)
```

During initialization, the project creates four monthly partitions:

```text
operations_2026_01
operations_2026_02
operations_2026_03
operations_2026_04
```

A default partition is also created:

```text
operations_default
```

It is used as a fallback for records whose dates do not match existing monthly partitions.

Additionally, a scheduled job creates future partitions daily:

```sql
select ensure_operations_partitions(date_trunc('month', current_date)::date, 6);
```

---

## Operation GUID Uniqueness

Since `operations` is a partitioned table by `operation_date`, PostgreSQL cannot enforce a global unique constraint only on `operation_guid` unless the partition key is included.

To provide global uniqueness, the project uses a separate registry table:

```sql
operation_guid_registry
```

Every operation GUID is inserted into this registry before the operation itself is inserted into `operations`.

If a duplicate GUID is used, the insert fails because `operation_guid` is the primary key of the registry table.

The `operations` table also has a primary key:

```sql
primary key (operation_date, operation_guid)
```

This is required for proper logical replication of `UPDATE` and `DELETE` operations on a partitioned table.

---

## Data Generation

The project contains the following PostgreSQL functions:

```sql
add_operation(...)
add_random_operation(...)
generate_operations(p_rows_count integer)
```

To generate 100,000 rows:

```sql
select generate_operations(100000);
```

The generated data covers the period:

```text
2026-01-01 — 2026-05-01
```

Approximately 70% of generated operations have `state = 1`, and 30% have `state = 0`.

---

## Scheduled Jobs

Scheduled jobs are implemented using `pg_cron`.

### Add pending operation every 5 seconds

```sql
select cron.schedule(
    'add-pending-operation-every-5-seconds',
    '5 seconds',
    'select add_random_operation(0);'
);
```

This job inserts a new operation with:

```text
state = 0
```

### Process pending operations every 3 seconds

```sql
select cron.schedule(
    'process-pending-operations-every-3-seconds',
    '3 seconds',
    'select process_pending_operations();'
);
```

This job updates pending operations from:

```text
state = 0
```

to:

```text
state = 1
```

The processing logic depends on the current second:

- if the current second is even, even `id` values are processed;
- if the current second is odd, odd `id` values are processed.

---

## Materialized View

The project contains a materialized view:

```sql
client_operation_totals_mv
```

It stores current total amounts by:

```text
clientId + operationType
```

Only processed operations are included:

```sql
where state = 1
```

The materialized view contains:

| Column | Description |
|---|---|
| `client_id` | Client id from JSONB message |
| `operation_type` | Operation type from JSONB message |
| `total_amount` | Total amount |
| `operations_count` | Number of operations |
| `last_operation_updated_at` | Last update timestamp |

The materialized view is refreshed after `state` changes from `0` to `1`.

---

## Logical Replication

The project uses logical replication.

On the primary database, a publication is created:

```sql
create publication t1_operations_publication
for table operations
with (
    publish = 'insert, update, delete',
    publish_via_partition_root = true
);
```

On the replica database, a subscription is created:

```sql
create subscription t1_operations_subscription
connection 'host=postgres_primary port=5432 dbname=t1_task_db user=replicator password=replicator_password'
publication t1_operations_publication
with (
    copy_data = true,
    create_slot = true,
    enabled = true
);
```

The replica receives changes from the primary `operations` table.

---

## How to Run

Start the project:

```bash
docker compose up -d --build
```

Stop and remove all data:

```bash
docker compose down -v
```

Connect to primary:

```bash
docker exec -it postgres_t1_primary psql -U app_user -d t1_task_db
```

Connect to replica:

```bash
docker exec -it postgres_t1_replica psql -U app_user -d t1_task_db
```

---

## Verification

### Check partitions

```sql
select
    inhrelid::regclass as partition_name,
    inhparent::regclass as parent_name
from pg_inherits
where inhparent = 'operations'::regclass
order by inhrelid::regclass::text;
```

### Generate 100,000 rows

```sql
select generate_operations(100000);
```

### Check row count

```sql
select count(*) from operations;
```

### Check partition distribution

```sql
select
    tableoid::regclass as partition_name,
    count(*) as rows_count
from operations
group by tableoid::regclass
order by partition_name;
```

### Check GUID uniqueness

```sql
select
    count(*) as total_rows,
    count(distinct operation_guid) as unique_guids
from operations;
```

### Check scheduled jobs

```sql
select
    jobid,
    jobname,
    schedule,
    command,
    active
from cron.job
order by jobid;
```

### Check scheduled job execution history

```sql
select
    jobid,
    status,
    start_time,
    end_time,
    return_message
from cron.job_run_details
order by start_time desc
limit 20;
```

### Check operation states

```sql
select
    state,
    count(*)
from operations
group by state
order by state;
```

### Check materialized view

```sql
select *
from client_operation_totals_mv
order by total_amount desc
limit 10;
```

### Check publication on primary

```sql
select
    pubname,
    pubinsert,
    pubupdate,
    pubdelete,
    pubviaroot
from pg_publication;
```

### Check subscription on replica

```sql
select
    subname,
    subenabled
from pg_subscription;
```

### Check replicated data

On primary:

```sql
select add_operation(
    '2026-02-15 12:00:00+00',
    999999,
    123.45,
    0,
    gen_random_uuid(),
    'UA000000000000000001',
    777,
    'online'
);
```

On replica:

```sql
select
    operation_date,
    id,
    amount,
    state,
    message
from operations
where id = 999999;
```

---

## Notes

### Why logical replication?

Logical replication was selected because the task requires replication of the created `T1` table to another instance. It allows replication of selected tables using publication and subscription.

### Why GUID registry?

The table is partitioned by `operation_date`. PostgreSQL requires unique constraints on partitioned tables to include the partition key. Therefore, a separate registry table is used to guarantee global uniqueness of `operation_guid`.

### Why materialized view refresh?

PostgreSQL materialized views are not updated automatically. The project explicitly refreshes the materialized view after pending operations are processed and their state changes from `0` to `1`.

### Why default partition?

The default partition prevents insert failures if an operation date does not match an existing monthly partition. In a production system, records from the default partition should be monitored and moved into proper monthly partitions when needed.