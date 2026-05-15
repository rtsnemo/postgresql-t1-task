do $$
begin
    if not exists (
        select 1
        from pg_roles
        where rolname = 'replicator'
    ) then
        create role replicator
        with login replication password 'replicator_password';
    end if;
end;
$$;

grant connect on database t1_task_db to replicator;
grant usage on schema public to replicator;
grant select on all tables in schema public to replicator;

alter default privileges in schema public
grant select on tables to replicator;

do $$
begin
    if not exists (
        select 1
        from pg_publication
        where pubname = 't1_operations_publication'
    ) then
        create publication t1_operations_publication
        for table operations
        with (
            publish = 'insert, update, delete',
            publish_via_partition_root = true
        );
    end if;
end;
$$;