# Домашнее задание: Триггеры, поддержка заполнения витрин

## Цель
Создать триггер для автоматической поддержки денормализованной витрины данных в актуальном состоянии при изменении данных в таблице продаж.

---

## 1. Подключение и подготовка структуры

Выполнено подключение к серверу Ubuntu и вход в консоль `psql` под пользователем `postgres`:

```bash
ssh -p 22 root@82.148.236.43
sudo -u postgres psql
```

![Подключение к серверу и PostgreSQL](images/Connect.png)

Создана база данных `hw_triggers`, схема `pract_functions` и три таблицы:
- `goods` — справочник товаров (`goods_id`, `good_name`, `good_price`);
- `sales` — таблица продаж (`sales_id`, `good_id`, `sales_time`, `sales_qty`);
- `good_sum_mart` — витрина данных (`good_name`, `sum_sale`).

```sql
CREATE DATABASE hw_triggers\(; \c\) hw_triggers

DROP SCHEMA IF EXISTS pract_functions CASCADE;
CREATE SCHEMA pract_functions;
SET search_path = pract_functions, public;
```

![Создание базы данных и схемы](images/CreateSchema.png)

Создание таблиц и наполнение справочника товаров и начальных продаж:

```sql
-- Товары
CREATE TABLE goods (
    goods_id integer PRIMARY KEY,
    good_name varchar(63) NOT NULL,
    good_price numeric(12,2) NOT NULL CHECK (good_price > 0.0)
);

INSERT INTO goods (goods_id, good_name, good_price) VALUES
(1, 'Спички хозяйственные', 0.50),
(2, 'Автомобиль Ferrari FXX K', 185000000.01);

-- Продажи
CREATE TABLE sales (
    sales_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    good_id integer REFERENCES goods (goods_id),
    sales_time timestamp with time zone DEFAULT now(),
    sales_qty integer CHECK (sales_qty > 0)
);

INSERT INTO sales (good_id, sales_qty) VALUES (1, 10), (1, 1), (1, 120), (2, 1);

-- Витрина (денормализованная таблица)
CREATE TABLE good_sum_mart (
    good_name varchar(63) NOT NULL,
    sum_sale numeric(16,2) NOT NULL
);
```

![Создание таблиц и наполнение начальными данными](images/CreateSchemaAndTable.png)

---

## 2. Заполнение витрины начальными данными

Перед созданием триггера витрина `good_sum_mart` заполнена агрегированными данными из существующих продаж:

```sql
INSERT INTO good_sum_mart (good_name, sum_sale)
SELECT G.good_name, SUM(G.good_price * S.sales_qty)
FROM goods G
INNER JOIN sales S ON S.good_id = G.goods_id
GROUP BY G.good_name;

SELECT * FROM good_sum_mart;
```

**Результат:**
- `Автомобиль Ferrari FXX K` — `185000000.01`
- `Спички хозяйственные` — `65.50` (`(10 + 1 + 120) × 0.50`)

![Первичное заполнение витрины](images/Sales.png)

---

## 3. Создание триггерной функции

Функция `update_good_sum_mart()` обрабатывает события `INSERT`, `UPDATE` и `DELETE` на таблице `sales` и синхронизирует суммы в `good_sum_mart`.

**Логика работы:**
- `INSERT` — вычисляет сумму новой продажи (`good_price * NEW.sales_qty`), обновляет запись в витрине, а если товара там ещё нет (`NOT FOUND`) — вставляет новую строку.
- `UPDATE` — вычитает старую сумму по `OLD` и прибавляет новую сумму по `NEW` (корректно учитывает изменение как количества `sales_qty`, так и самого товара `good_id`).
- `DELETE` — вычитает сумму удалённой продажи (`good_price * OLD.sales_qty`).

```sql
CREATE OR REPLACE FUNCTION update_good_sum_mart()
RETURNS trigger AS \[ DECLARE v_good_name varchar(63); v_price numeric(12,2); BEGIN IF TG_OP = 'INSERT' THEN SELECT good_name, good_price INTO v_good_name, v_price FROM goods WHERE goods_id = NEW.good_id;          UPDATE good_sum_mart SET sum_sale = sum_sale + (v_price * NEW.sales_qty) WHERE good_name = v_good_name;          IF NOT FOUND THEN INSERT INTO good_sum_mart (good_name, sum_sale) VALUES (v_good_name, v_price * NEW.sales_qty); END IF;      ELSIF TG_OP = 'UPDATE' THEN -- Убираем старую сумму SELECT good_name, good_price INTO v_good_name, v_price FROM goods WHERE goods_id = OLD.good_id;          UPDATE good_sum_mart SET sum_sale = sum_sale - (v_price * OLD.sales_qty) WHERE good_name = v_good_name;          -- Добавляем новую сумму SELECT good_name, good_price INTO v_good_name, v_price FROM goods WHERE goods_id = NEW.good_id;          UPDATE good_sum_mart SET sum_sale = sum_sale + (v_price * NEW.sales_qty) WHERE good_name = v_good_name;          IF NOT FOUND THEN INSERT INTO good_sum_mart (good_name, sum_sale) VALUES (v_good_name, v_price * NEW.sales_qty); END IF;      ELSIF TG_OP = 'DELETE' THEN SELECT good_name, good_price INTO v_good_name, v_price FROM goods WHERE goods_id = OLD.good_id;          UPDATE good_sum_mart SET sum_sale = sum_sale - (v_price * OLD.sales_qty) WHERE good_name = v_good_name; END IF;      RETURN NULL; END; \] LANGUAGE plpgsql;
```

![Создание триггерной функции (начало)](images/CreateFunction.png)

![Создание триггерной функции (завершение)](images/CreateFunction2.png)

---

## 4. Создание триггера

Создан построчный (`FOR EACH ROW`) триггер `trg_sales_sum_mart`, срабатывающий после (`AFTER`) вставки, обновления или удаления записей в таблице `sales`:

```sql
CREATE TRIGGER trg_sales_sum_mart
AFTER INSERT OR UPDATE OR DELETE ON sales
FOR EACH ROW
EXECUTE FUNCTION update_good_sum_mart();
```

![Создание триггера](images/CreateTrigger.png)

---

## 5. Тестирование работы триггера

Проведены последовательные проверки всех трёх операций DML на таблице `sales`:

### 1. Проверка `INSERT`
Добавлена продажа 5 единиц товара `goods_id = 1` («Спички хозяйственные»):
```sql
INSERT INTO sales (good_id, sales_qty) VALUES (1, 5);
SELECT * FROM good_sum_mart;
```
**Результат:** сумма по товару «Спички хозяйственные» увеличилась на `2.50` (`5 × 0.50`) и составила **`68.00`**.

### 2. Проверка `UPDATE`
Количество в добавленной продаже (`sales_id = 5`) увеличено с `5` до `10`:
```sql
SELECT sales_id, good_id, sales_qty FROM sales ORDER BY sales_id DESC LIMIT 1;
UPDATE sales SET sales_qty = 10 WHERE sales_id = 5;
SELECT * FROM good_sum_mart;
```
**Результат:** сумма увеличилась ещё на `2.50` (разница `(10 - 5) × 0.50`) и составила **`70.50`**.

### 3. Проверка `DELETE`
Продажа `sales_id = 5` удалена из таблицы `sales`:
```sql
DELETE FROM sales WHERE sales_id = 5;
SELECT * FROM good_sum_mart;
```
**Результат:** сумма уменьшилась на `5.00` (`10 × 0.50`) и вернулась к исходному значению **`65.50`**.

![Тестирование операций INSERT, UPDATE и DELETE](images/WorkingWithTable.png)

---

## 6. Задание со звёздочкой

**Вопрос:** *Чем схема «витрина + триггер» предпочтительнее отчёта «по требованию» (кроме производительности)? Подсказка: возможны изменения цен.*

**Ответ:**
Витрина позволяет фиксировать историческую цену товара на момент совершения продажи. Если цена товара в справочнике `goods` изменится (например, «Спички хозяйственные» подорожают с `0.50` до `1.00`), обычный отчёт «по требованию» (`SELECT ... JOIN goods`) пересчитает все прошлые продажи по новой цене, что приведёт к искажению финансовой отчётности. Витрина же хранит накопленную сумму, рассчитанную по актуальной на момент каждой сделки цене.

**Архитектурный нюанс текущей реализации:**
В рамках исходной структуры таблиц триггер при срабатывании каждый раз запрашивает текущую цену `good_price` из таблицы `goods`. Если цена в `goods` изменится *после* совершения продажи, а затем эту старую продажу отредактируют (`UPDATE`) или удалят (`DELETE`), триггер вычтет сумму по *новой* цене вместо той, по которой товар был продан изначально. Для полноценного промышленного решения в таблицу `sales` следует добавить колонку `sale_price` (фиксирующую цену в момент вставки строки), чтобы при `UPDATE` и `DELETE` триггер опирался на `OLD.sale_price`.
