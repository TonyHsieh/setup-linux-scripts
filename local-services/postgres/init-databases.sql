-- Shared PostgreSQL 16 + pgvector initialization (v2.5 Control Plane)
-- Default database 'affine' is created by POSTGRES_DB; create 'forgejo' alongside it
-- so both AFFiNE and Forgejo share one pg_dump backup target.
SELECT 'CREATE DATABASE forgejo'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'forgejo')\gexec
