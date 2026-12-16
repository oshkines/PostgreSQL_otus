# Домашнее задание: Репликация

## Цель
Реализовать отказоустойчивый миникластер с логической репликацией между тремя узлами PostgreSQL.

---

## Схема стенда

На сервере Ubuntu развёрнуты три изолированных кластера PostgreSQL 16 (имитация трёх виртуальных машин):
- **ВМ1 (`main`, порт `5432`)** — пишет в таблицу `test`, публикует `pub_test`, подписан на `test2` с ВМ2;
- **ВМ2 (`main2`, порт `5433`)** — пишет в таблицу `test2`, публикует `pub_test2`, подписан на `test` с ВМ1;
- **ВМ3 (`main3`, порт `5434`)** — узел консолидации и чтения, подписан на обе таблицы (`test` и `test2`).

Во всех кластерах активирован режим `wal_level = logical`.

---

## Ход выполнения

### 1. Подготовка и запуск кластеров

Проверен исходный кластер `main` на порту `5432`:

```bash
pg_lsclusters
```

![Исходный кластер main](images/Clasters.png)

С помощью `pg_createcluster` созданы два дополнительных кластера `main2` (порт `5433`) и `main3` (порт `5434`):

```bash
sudo pg_createcluster 16 main2
sudo pg_createcluster 16 main3
```

![Создание кластера main2](images/CreateClasters.png)

![Создание кластера main3](images/CreateClasters2.png)

Проверены назначенные порты в конфигурационных файлах `postgresql.conf` новых кластеров:

```bash
sudo grep '^port' /etc/postgresql/16/main2/postgresql.conf
sudo grep '^port' /etc/postgresql/16/main3/postgresql.conf
```

![Проверка портов 5433 и 5434](images/ScanPort.png)

Кластеры `main2` и `main3` запущены, проверен статус всех трёх экземпляров (`online`):

```bash
sudo pg_ctlcluster 16 main2 start
sudo pg_ctlcluster 16 main3 start
pg_lsclusters
```

![Запуск кластеров main2 и main3 и проверка статуса](images/StartClasters.png)

---

### 2. Настройка `wal_level = logical`

В `postgresql.conf` каждого из трёх кластеров включён уровень журналирования `wal_level = logical`, выполнен перезапуск и проверка параметра:

```bash
sudo sed -i "s/^#*wal_level = .*/wal_level = logical/" /etc/postgresql/16/main/postgresql.conf
sudo sed -i "s/^#*wal_level = .*/wal_level = logical/" /etc/postgresql/16/main2/postgresql.conf
sudo sed -i "s/^#*wal_level = .*/wal_level = logical/" /etc/postgresql/16/main3/postgresql.conf

sudo pg_ctlcluster 16 main restart
sudo pg_ctlcluster 16 main2 restart
sudo pg_ctlcluster 16 main3 restart

sudo -u postgres psql -p 5432 -c "SHOW wal_level;"
sudo -u postgres psql -p 5433 -c "SHOW wal_level;"
sudo -u postgres psql -p 5434 -c "SHOW wal_level;"
```

![Включение и проверка wal_level = logical](images/logical.png)

---

### 3. Настройка аутентификации (`pg_hba.conf`)

Проверены текущие сетевые настройки (`listen_addresses`) и правила доступа в `pg_hba.conf` всех трёх кластеров:

```bash
sudo grep '^listen_addresses' /etc/postgresql/16/main*/postgresql.conf
sudo grep -E '^(host|local)' /etc/postgresql/16/main*/pg_hba.conf | grep -v '^#'
```

![Проверка listen_addresses и pg_hba.conf](images/pg_hba.png)

В `pg_hba.conf` каждого кластера добавлено разрешение на локальные TCP-подключения с `127.0.0.1/32` для работы подписок:

```bash
echo "host all all 127.0.0.1/32 md5" | sudo tee -a /etc/postgresql/16/main/pg_hba.conf
echo "host all all 127.0.0.1/32 md5" | sudo tee -a /etc/postgresql/16/main2/pg_hba.conf
echo "host all all 127.0.0.1/32 md5" | sudo tee -a /etc/postgresql/16/main3/pg_hba.conf
```

![Добавление правил доступа 127.0.0.1/32 в pg_hba.conf](images/Add.png)

---

### 4. Создание баз данных, таблиц и публикаций

#### ВМ1 (порт `5432`)
Первая попытка вставки блока команд целиком вызвала ошибку парсинга метакоманды `\c` (слияние со следующей строкой):

![Попытка создания БД и таблицы на порту 5432](images/CreateTable.png)

После выполнения команд по отдельности в базе `replicadb` на ВМ1 создана таблица `test` и публикация `pub_test`:

```sql
sudo -u postgres psql -p 5432

CREATE DATABASE replicadb\(; \c\) replicadb
CREATE TABLE test (id int, data text);
CREATE PUBLICATION pub_test FOR TABLE test;
\dt
```

![Создание таблицы test и публикации pub_test на ВМ1](images/Replicadb.png)

#### ВМ2 (порт `5433`)
В базе `replicadb` на ВМ2 создана таблица `test2` и публикация `pub_test2`:

```sql
sudo -u postgres psql -p 5433

CREATE DATABASE replicadb\(; \c\) replicadb
CREATE TABLE test2 (id int, data text);
CREATE PUBLICATION pub_test2 FOR TABLE test2;
\dt
SELECT * FROM pg_publication;
```

![Создание таблицы test2 и публикации pub_test2 на ВМ2](images/Replicadb2.png)

#### ВМ3 (порт `5434`)
В базе `replicadb` на ВМ3 созданы обе целевые таблицы (`test` и `test2`) для приёма данных с ВМ1 и ВМ2:

```sql
sudo -u postgres psql -p 5434

CREATE DATABASE replicadb\(; \c\) replicadb
CREATE TABLE test (id int, data text);
CREATE TABLE test2 (id int, data text);
```

![Создание БД replicadb и таблиц test и test2 на ВМ3](images/Replicadb3.png)

---

### 5. Настройка паролей и создание подписок

Для подключения подписок по TCP установлен пароль пользователя `postgres` на всех трёх узлах:

```bash
sudo -u postgres psql -p 5432 -c "ALTER USER postgres PASSWORD 'postgres';"
sudo -u postgres psql -p 5433 -c "ALTER USER postgres PASSWORD 'postgres';"
sudo -u postgres psql -p 5434 -c "ALTER USER postgres PASSWORD 'postgres';"
```

#### ВМ2 (`5433`) — подписка на `test` с ВМ1 (`5432`)
При первой попытке создания подписки получена ошибка `relation "public.test" does not exist`. После предварительного создания таблицы `test` подписка `sub_test` успешно создана:

```sql
sudo -u postgres psql -p 5433 -d replicadb

CREATE TABLE test (id int, data text);
CREATE SUBSCRIPTION sub_test
CONNECTION 'host=127.0.0.1 port=5432 dbname=replicadb user=postgres password=postgres'
PUBLICATION pub_test;
```

![Создание таблицы test и подписки sub_test на ВМ2](images/Subscription.png)

#### ВМ1 (`5432`) — подписка на `test2` с ВМ2 (`5433`)
На ВМ1 создана таблица `test2` и подписка `sub_test2`:

```sql
sudo -u postgres psql -p 5432 -d replicadb

CREATE TABLE test2 (id int, data text);
CREATE SUBSCRIPTION sub_test2
CONNECTION 'host=127.0.0.1 port=5433 dbname=replicadb user=postgres password=postgres'
PUBLICATION pub_test2;
```

![Создание таблицы test2 и подписки sub_test2 на ВМ1](images/Subscription2.png)

#### ВМ3 (`5434`) — подписка на обе публикации
На ВМ3 оформлены две подписки: `sub_test_from_vm1` (порт `5432`) и `sub_test2_from_vm2` (порт `5433`):

```sql
sudo -u postgres psql -p 5434 -d replicadb

CREATE SUBSCRIPTION sub_test_from_vm1
CONNECTION 'host=127.0.0.1 port=5432 dbname=replicadb user=postgres password=postgres'
PUBLICATION pub_test;

CREATE SUBSCRIPTION sub_test2_from_vm2
CONNECTION 'host=127.0.0.1 port=5433 dbname=replicadb user=postgres password=postgres'
PUBLICATION pub_test2;
```

![Создание подписок sub_test_from_vm1 и sub_test2_from_vm2 на ВМ3](images/Subscription3.png)

---

### 6. Тестирование репликации

Выполнена проверка репликации в обоих направлениях:

1. **Запись в `test` на ВМ1 (`5432`)** и проверка появления записи на ВМ2 (`5433`) и ВМ3 (`5434`):
```bash
sudo -u postgres psql -p 5432 -d replicadb -c "INSERT INTO test VALUES (1, 'from_vm1');"
sudo -u postgres psql -p 5433 -d replicadb -c "SELECT * FROM test;"
sudo -u postgres psql -p 5434 -d replicadb -c "SELECT * FROM test;"
```

2. **Запись в `test2` на ВМ2 (`5433`)** и проверка появления записи на ВМ1 (`5432`) и ВМ3 (`5434`):
```bash
sudo -u postgres psql -p 5433 -d replicadb -c "INSERT INTO test2 VALUES (1, 'from_vm2');"
sudo -u postgres psql -p 5432 -d replicadb -c "SELECT * FROM test2;"
sudo -u postgres psql -p 5434 -d replicadb -c "SELECT * FROM test2;"
```

**Результат:** обе вставки (`from_vm1` и `from_vm2`) корректно реплицировались на все подписанные узлы.

![Тестирование репликации между кластерами 5432, 5433 и 5434](images/Test.png)

---

## Решенные проблемы

1. **Ошибка `relation "public.test" does not exist` при создании подписки:** логическая репликация в PostgreSQL не передаёт DDL-команды (`CREATE TABLE`). Перед запуском `CREATE SUBSCRIPTION` необходимо предварительно создать таблицы с идентичной структурой на всех узлах-подписчиках.
2. **Ошибка `invalid integer value "test" for connection option "port"`:** возникла при пакетной вставке метакоманды `\c replicadb` вместе с SQL-запросами (следующая строка была интерпретирована как аргумент порта для `\c`). Решено пошаговым выполнением команд.
3. **Аутентификация при TCP-подключении подписок:** по умолчанию локальные подключения через `peer` не подходят для репликации по `127.0.0.1`. Проблема решена назначением пароля пользователю `postgres` на всех узлах и настройкой `pg_hba.conf`.

## Выводы
Сконфигурирована и протестирована схема логической репликации между тремя независимыми кластерами PostgreSQL 16. Узлы ВМ1 и ВМ2 осуществляют перекрёстный обмен данными по своим таблицам (`test` и `test2`), а узел ВМ3 агрегирует изменения из обоих источников в единой базе для последующего чтения.
