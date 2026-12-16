-- ============================================================================
-- Домашнее задание: Логическая репликация (3 кластера PostgreSQL 16)
-- ============================================================================

-- 1. Подготовка, настройка wal_level, pg_hba.conf и запуск кластеров (выполняется в bash)
-- pg_lsclusters
-- sudo pg_createcluster 16 main2
-- sudo pg_createcluster 16 main3
-- sudo grep '^port' /etc/postgresql/16/main2/postgresql.conf
-- sudo grep '^port' /etc/postgresql/16/main3/postgresql.conf
--
-- sudo pg_ctlcluster 16 main2 start
-- sudo pg_ctlcluster 16 main3 start
-- pg_lsclusters
--
-- sudo sed -i "s/^#*wal_level = .*/wal_level = logical/" /etc/postgresql/16/main/postgresql.conf
-- sudo sed -i "s/^#*wal_level = .*/wal_level = logical/" /etc/postgresql/16/main2/postgresql.conf
-- sudo sed -i "s/^#*wal_level = .*/wal_level = logical/" /etc/postgresql/16/main3/postgresql.conf
--
-- echo "host all all 127.0.0.1/32 md5" | sudo tee -a /etc/postgresql/16/main/pg_hba.conf
-- echo "host all all 127.0.0.1/32 md5" | sudo tee -a /etc/postgresql/16/main2/pg_hba.conf
-- echo "host all all 127.0.0.1/32 md5" | sudo tee -a /etc/postgresql/16/main3/pg_hba.conf
--
-- sudo pg_ctlcluster 16 main restart
-- sudo pg_ctlcluster 16 main2 restart
-- sudo pg_ctlcluster 16 main3 restart
--
-- sudo -u postgres psql -p 5432 -c "SHOW wal_level;"
-- sudo -u postgres psql -p 5433 -c "SHOW wal_level;"
-- sudo -u postgres psql -p 5434 -c "SHOW wal_level;"

-- 2. Настройка БД, таблиц и публикаций на ВМ1 (порт 5432)
-- Вход: sudo -u postgres psql -p 5432

CREATE DATABASE replicadb;
\c replicadb

CREATE TABLE test (id int, data text);
CREATE PUBLICATION pub_test FOR TABLE test;
\dt
SELECT * FROM pg_publication;
\q

-- 3. Настройка БД, таблиц и публикаций на ВМ2 (порт 5433)
-- Вход: sudo -u postgres psql -p 5433

CREATE DATABASE replicadb;
\c replicadb

CREATE TABLE test2 (id int, data text);
CREATE PUBLICATION pub_test2 FOR TABLE test2;
\dt
SELECT * FROM pg_publication;
\q

-- 4. Настройка БД и целевых таблиц на ВМ3 (порт 5434)
-- Вход: sudo -u postgres psql -p 5434

CREATE DATABASE replicadb;
\c replicadb

CREATE TABLE test (id int, data text);
CREATE TABLE test2 (id int, data text);
\q

-- 5. Установка паролей пользователя postgres для TCP-репликации (выполняется в bash)
-- sudo -u postgres psql -p 5432 -c "ALTER USER postgres PASSWORD 'postgres';"
-- sudo -u postgres psql -p 5433 -c "ALTER USER postgres PASSWORD 'postgres';"
-- sudo -u postgres psql -p 5434 -c "ALTER USER postgres PASSWORD 'postgres';"

-- 6. Создание целевой таблицы и подписки на ВМ2 (порт 5433)
-- Вход: sudo -u postgres psql -p 5433 -d replicadb

CREATE TABLE test (id int, data text);
CREATE SUBSCRIPTION sub_test
CONNECTION 'host=127.0.0.1 port=5432 dbname=replicadb user=postgres password=postgres'
PUBLICATION pub_test;
\q

-- 7. Создание целевой таблицы и подписки на ВМ1 (порт 5432)
-- Вход: sudo -u postgres psql -p 5432 -d replicadb

CREATE TABLE test2 (id int, data text);
CREATE SUBSCRIPTION sub_test2
CONNECTION 'host=127.0.0.1 port=5433 dbname=replicadb user=postgres password=postgres'
PUBLICATION pub_test2;
\q

-- 8. Создание подписок на обе публикации на ВМ3 (порт 5434)
-- Вход: sudo -u postgres psql -p 5434 -d replicadb

CREATE SUBSCRIPTION sub_test_from_vm1
CONNECTION 'host=127.0.0.1 port=5432 dbname=replicadb user=postgres password=postgres'
PUBLICATION pub_test;

CREATE SUBSCRIPTION sub_test2_from_vm2
CONNECTION 'host=127.0.0.1 port=5433 dbname=replicadb user=postgres password=postgres'
PUBLICATION pub_test2;
\q

-- 9. Тестирование репликации (выполняется в bash)
-- Проверка репликации с ВМ1 (5432) на ВМ2 (5433) и ВМ3 (5434):
-- sudo -u postgres psql -p 5432 -d replicadb -c "INSERT INTO test VALUES (1, 'from_vm1');"
-- sudo -u postgres psql -p 5433 -d replicadb -c "SELECT * FROM test;"
-- sudo -u postgres psql -p 5434 -d replicadb -c "SELECT * FROM test;"
--
-- Проверка репликации с ВМ2 (5433) на ВМ1 (5432) и ВМ3 (5434):
-- sudo -u postgres psql -p 5433 -d replicadb -c "INSERT INTO test2 VALUES (1, 'from_vm2');"
-- sudo -u postgres psql -p 5432 -d replicadb -c "SELECT * FROM test2;"
-- sudo -u postgres psql -p 5434 -d replicadb -c "SELECT * FROM test2;"
