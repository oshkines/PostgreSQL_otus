-- =====================================================================
-- Домашнее задание: Триггеры, поддержка заполнения витрин
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Подготовка базы данных
-- ---------------------------------------------------------------------
-- Создаём отдельную базу для ДЗ (выполняется из-под postgres в базе postgres)
-- CREATE DATABASE hw_triggers;
-- \c hw_triggers

-- ---------------------------------------------------------------------
-- 1. Создание схемы и таблиц
-- ---------------------------------------------------------------------

-- Удаляем старую схему, если есть
DROP SCHEMA IF EXISTS pract_functions CASCADE;
CREATE SCHEMA pract_functions;
SET search_path = pract_functions, public;

-- Таблица товаров
CREATE TABLE goods (
    goods_id integer PRIMARY KEY,
    good_name varchar(63) NOT NULL,
    good_price numeric(12,2) NOT NULL CHECK (good_price > 0.0)
);

INSERT INTO goods (goods_id, good_name, good_price) VALUES
(1, 'Спички хозайственные', 0.50),
(2, 'Автомобиль Ferrari FXX K', 185000000.01);

-- Таблица продаж
CREATE TABLE sales (
    sales_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    good_id integer REFERENCES goods (goods_id),
    sales_time timestamp with time zone DEFAULT now(),
    sales_qty integer CHECK (sales_qty > 0)
);

INSERT INTO sales (good_id, sales_qty) VALUES (1, 10), (1, 1), (1, 120), (2, 1);

-- Витрина (денормализованная таблица для быстрого отчёта)
CREATE TABLE good_sum_mart (
    good_name varchar(63) NOT NULL,
    sum_sale numeric(16,2) NOT NULL
);

-- ---------------------------------------------------------------------
-- 2. Заполнение витрины начальными данными
-- ---------------------------------------------------------------------

INSERT INTO good_sum_mart (good_name, sum_sale)
SELECT G.good_name, SUM(G.good_price * S.sales_qty)
FROM goods G
INNER JOIN sales S ON S.good_id = G.goods_id
GROUP BY G.good_name;

SELECT * FROM good_sum_mart;

-- ---------------------------------------------------------------------
-- 3. Создание триггерной функции
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION update_good_sum_mart()
RETURNS trigger AS $$
DECLARE
    v_good_name varchar(63);
    v_price numeric(12,2);
BEGIN
    IF TG_OP = 'INSERT' THEN
        -- Получаем имя и цену товара
        SELECT good_name, good_price INTO v_good_name, v_price
        FROM goods WHERE goods_id = NEW.good_id;

        -- Обновляем витрину
        UPDATE good_sum_mart
        SET sum_sale = sum_sale + (v_price * NEW.sales_qty)
        WHERE good_name = v_good_name;

        -- Если товара ещё нет в витрине — вставляем
        IF NOT FOUND THEN
            INSERT INTO good_sum_mart (good_name, sum_sale)
            VALUES (v_good_name, v_price * NEW.sales_qty);
        END IF;

    ELSIF TG_OP = 'UPDATE' THEN
        -- Убираем старую сумму
        SELECT good_name, good_price INTO v_good_name, v_price
        FROM goods WHERE goods_id = OLD.good_id;

        UPDATE good_sum_mart
        SET sum_sale = sum_sale - (v_price * OLD.sales_qty)
        WHERE good_name = v_good_name;

        -- Добавляем новую сумму
        SELECT good_name, good_price INTO v_good_name, v_price
        FROM goods WHERE goods_id = NEW.good_id;

        UPDATE good_sum_mart
        SET sum_sale = sum_sale + (v_price * NEW.sales_qty)
        WHERE good_name = v_good_name;

        IF NOT FOUND THEN
            INSERT INTO good_sum_mart (good_name, sum_sale)
            VALUES (v_good_name, v_price * NEW.sales_qty);
        END IF;

    ELSIF TG_OP = 'DELETE' THEN
        -- Вычитаем сумму
        SELECT good_name, good_price INTO v_good_name, v_price
        FROM goods WHERE goods_id = OLD.good_id;

        UPDATE good_sum_mart
        SET sum_sale = sum_sale - (v_price * OLD.sales_qty)
        WHERE good_name = v_good_name;
    END IF;

    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

-- ---------------------------------------------------------------------
-- 4. Создание триггера
-- ---------------------------------------------------------------------

CREATE TRIGGER trg_sales_sum_mart
AFTER INSERT OR UPDATE OR DELETE ON sales
FOR EACH ROW
EXECUTE FUNCTION update_good_sum_mart();

-- ---------------------------------------------------------------------
-- 5. Тестирование
-- ---------------------------------------------------------------------

-- 5.1 INSERT: добавляем 5 спичек
INSERT INTO sales (good_id, sales_qty) VALUES (1, 5);
SELECT * FROM good_sum_mart;
-- Ожидаем: «Спички» = 68.00 (65.50 + 2.50)

-- 5.2 UPDATE: меняем количество на 10
-- Находим sales_id последней вставленной продажи
SELECT sales_id, good_id, sales_qty FROM sales ORDER BY sales_id DESC LIMIT 1;
-- Предположим, это sales_id = 5
UPDATE sales SET sales_qty = 10 WHERE sales_id = 5;
SELECT * FROM good_sum_mart;
-- Ожидаем: «Спички» = 70.50 (68.00 + 2.50)

-- 5.3 DELETE: удаляем продажу
DELETE FROM sales WHERE sales_id = 5;
SELECT * FROM good_sum_mart;
-- Ожидаем: «Спички» = 65.50 (вернулось к исходному)

-- ---------------------------------------------------------------------
-- 6. Задание со звёздочкой (ответ в report.md)
-- ---------------------------------------------------------------------
-- Вопрос: Чем схема «витрина + триггер» предпочтительнее отчёта «по требованию»
-- (кроме производительности)? Подсказка: возможны изменения цен.
-- Ответ: витрина фиксирует историческую цену на момент продажи, что защищает
-- финансовую отчётность от искажений при изменении цены товара.