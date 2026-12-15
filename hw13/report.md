# Домашнее задание: Бэкапы (логическое копирование и восстановление)

## Цель
Освоить инструменты логического резервного копирования в PostgreSQL (`\copy`, `pg_dump`) и выполнить выборочное восстановление данных (`pg_restore`).

---

## Ход выполнения

### 1. Подготовка базы, схемы и таблиц
Выполнен вход в консоль `psql`, создана база данных `test_db`, схема `my_schema` и две таблицы одинаковой структуры: `table1` и `table2`. Таблица `table1` заполнена 100 тестовыми строками с помощью генератора `generate_series`.

```sql
sudo -u postgres psql

CREATE DATABASE test_db\(; \c\) test_db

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
```

**Результат:** в `my_schema.table1` добавлено `100` строк.

![Создание базы данных, схемы и тестовых таблиц](images/CreateBase.png)

---

### 2. Создание каталога для бэкапов
Создан каталог `/var/lib/postgresql/backups` для хранения резервных копий и передан во владение пользователю `postgres`, чтобы сервер СУБД и клиентские утилиты имели права на запись.

```bash
sudo mkdir -p /var/lib/postgresql/backups
sudo chown postgres:postgres /var/lib/postgresql/backups
ls -ld /var/lib/postgresql/backups
```

![Создание каталога для бэкапов и настройка прав](images/CatalogForBackUp.png)

---

### 3. Бэкап через `\copy` (выгрузка `table1` в CSV)
Выполнена выгрузка содержимого таблицы `my_schema.table1` в CSV-файл с сохранением заголовков столбцов (`HEADER true`).

```sql
sudo -u postgres psql -d test_db

\copy my_schema.table1 TO '/var/lib/postgresql/backups/table1.csv' WITH (FORMAT csv, HEADER true);
\! ls -lh /var/lib/postgresql/backups/table1.csv
```

**Результат:** выгружено `100` строк (`COPY 100`), создан файл `table1.csv` размером `1.1K`.

![Выгрузка таблицы table1 в CSV через \copy](images/CopyBackUp.png)

---

### 4. Восстановление из CSV в `table2`
Данные из файла `table1.csv` загружены в пустую таблицу `my_schema.table2`.

```sql
\copy my_schema.table2 FROM '/var/lib/postgresql/backups/table1.csv' WITH (FORMAT csv, HEADER true);
SELECT count(*) FROM my_schema.table2;
```

**Результат:** в таблицу `my_schema.table2` успешно загружено `100` строк.

![Загрузка данных из CSV в таблицу table2](images/restored_db.png)

---

### 5. Бэкап через `pg_dump -Fc` (только схема `my_schema`)
Создан резервный дамп схемы `my_schema` из базы `test_db` в кастомном сжатом формате (`-Fc`).

```bash
sudo -u postgres pg_dump -d test_db -n my_schema -Fc > /var/lib/postgresql/backups/my_schema.dump
ls -lh /var/lib/postgresql/backups/my_schema.dump
```

**Результат:** сформирован бинарный архив `my_schema.dump` размером `4.3K`.

![Создание кастомного дампа схемы my_schema с помощью pg_dump](images/BackUpPg_dump.png)

---

### 6. Восстановление в `restored_db` (только `table2`)
Создана чистая база данных `restored_db` и целевая схема `my_schema`, после чего из дампа выборочно восстановлена только таблица `table2` (`-t table2`).

```bash
sudo -u postgres psql -c "CREATE DATABASE restored_db;"
sudo -u postgres psql -d restored_db -c "CREATE SCHEMA my_schema;"
sudo -u postgres pg_restore -d restored_db -n my_schema -t table2 /var/lib/postgresql/backups/my_schema.dump
sudo -u postgres psql -d restored_db -c "SELECT count(*) FROM my_schema.table2;"
```

**Результат:** в базе `restored_db` создана и заполнена таблица `my_schema.table2` (`100` строк).

![Выборочное восстановление таблицы table2 в новую базу restored_db](images/Restory.png)

---

### 7. Проверка состава восстановленных объектов
Выполнена проверка списка таблиц в схеме `my_schema` новой базы `restored_db`, чтобы убедиться в отсутствии `table1`.

```bash
sudo -u postgres psql -d restored_db -c "\dt my_schema.*"
```

**Результат:** в схеме `my_schema` присутствует исключительно таблица `table2` (`1 row`), таблица `table1` не восстанавливалась.

![Проверка списка таблиц в схеме my_schema базы restored_db](images/Finish.png)

---

## Решенные проблемы и выводы

1. **Права доступа к каталогу бэкапов:** каталог, созданный от имени `root`, не позволяет процессу PostgreSQL или пользователю `postgres` записывать файлы при выполнении `\copy` или перенаправлении вывода `pg_dump`. Проблема решена сменой владельца директории на `postgres:postgres`.
2. **Подготовка схемы перед `pg_restore`:** при использовании флага `-t table2` утилита `pg_restore` восстанавливает только саму таблицу и её данные, но не создаёт родительскую схему `my_schema`. Схему необходимо создать в целевой базе заранее.
3. **Точечное восстановление:** кастомный формат дампа (`-Fc`) в связке с `pg_restore -n ... -t ...` позволяет быстро извлекать отдельные таблицы из общего архива без разворачивания всей базы данных.
4. **Логическое vs физическое копирование:** логические бэкапы (`\copy`, `pg_dump`) удобны для миграции между версиями PostgreSQL и выборочного восстановления объектов, тогда как для быстрого аварийного восстановления всего кластера на определённый момент времени (PITR) применяются физические бэкапы (`pg_basebackup` + WAL-архивация).
