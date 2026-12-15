-- ============================================================================
-- Домашнее задание: Бэкапы (логическое копирование и восстановление)
-- ============================================================================

-- 1. Подготовка базы, схемы и таблиц (выполняется в psql)
-- Вход в консоль: sudo -u postgres psql

CREATE DATABASE test_db;
\c test_db

CREATE SCHEMA my_schema;

CREATE TABLE my_schema.table1 (
    id integer,
    name text
);

CREATE TABLE my_schema.table2 (
    id integer,
    name text
);

INSERT INTO my_schema.table1 (id, name)
SELECT i, 'Name ' || i FROM generate_series(1, 100) AS i;

SELECT count(*) FROM my_schema.table1;
\q

-- 2. Создание каталога для бэкапов и настройка прав (выполняется в bash)
-- sudo mkdir -p /var/lib/postgresql/backups
-- sudo chown postgres:postgres /var/lib/postgresql/backups
-- ls -ld /var/lib/postgresql/backups

-- 3. Бэкап через \copy — выгрузка table1 в CSV (выполняется в psql -d test_db)
-- Вход в базу: sudo -u postgres psql -d test_db

\copy my_schema.table1 TO '/var/lib/postgresql/backups/table1.csv' WITH (FORMAT csv, HEADER true);
\! ls -lh /var/lib/postgresql/backups/table1.csv

-- 4. Восстановление из CSV в table2 (выполняется в psql -d test_db)

\copy my_schema.table2 FROM '/var/lib/postgresql/backups/table1.csv' WITH (FORMAT csv, HEADER true);
SELECT count(*) FROM my_schema.table2;
\q

-- 5. Бэкап через pg_dump -Fc — только схема my_schema (выполняется в bash)
-- sudo -u postgres pg_dump -d test_db -n my_schema -Fc > /var/lib/postgresql/backups/my_schema.dump
-- ls -lh /var/lib/postgresql/backups/my_schema.dump

-- 6. Восстановление в restored_db — только таблица table2 (выполняется в bash)
-- sudo -u postgres psql -c "CREATE DATABASE restored_db;"
-- sudo -u postgres psql -d restored_db -c "CREATE SCHEMA my_schema;"
-- sudo -u postgres pg_restore -d restored_db -n my_schema -t table2 /var/lib/postgresql/backups/my_schema.dump
-- sudo -u postgres psql -d restored_db -c "SELECT count(*) FROM my_schema.table2;"

-- 7. Проверка, что table1 не восстановилась (выполняется в bash)
-- sudo -u postgres psql -d restored_db -c "\dt my_schema.*"
