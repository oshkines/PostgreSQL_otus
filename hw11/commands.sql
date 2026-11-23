-- =========================================================================
-- Домашнее задание: Секционирование таблицы. Итоговый скрипт команд
-- =========================================================================

-- 1. Анализ структуры и диапазона данных исходной таблицы
SELECT min(book_date), max(book_date), count(*) FROM bookings;


-- 2. Создание схемы и секционированной таблицы (RANGE по book_date)
CREATE SCHEMA IF NOT EXISTS partitions;

CREATE TABLE partitions.bookings (
    book_ref character(6) NOT NULL,
    book_date timestamptz NOT NULL,
    total_amount numeric(10,2) NOT NULL,
    PRIMARY KEY (book_ref, book_date)
) PARTITION BY RANGE (book_date);

-- Создание месячных секций и DEFAULT-секции
CREATE TABLE partitions.bookings_2025_09 PARTITION OF partitions.bookings
    FOR VALUES FROM ('2025-09-01') TO ('2025-10-01');
CREATE TABLE partitions.bookings_2025_10 PARTITION OF partitions.bookings
    FOR VALUES FROM ('2025-10-01') TO ('2025-11-01');
CREATE TABLE partitions.bookings_2025_11 PARTITION OF partitions.bookings
    FOR VALUES FROM ('2025-11-01') TO ('2025-12-01');
CREATE TABLE partitions.bookings_2025_12 PARTITION OF partitions.bookings
    FOR VALUES FROM ('2025-12-01') TO ('2026-01-01');
CREATE TABLE partitions.bookings_2026_01 PARTITION OF partitions.bookings
    FOR VALUES FROM ('2026-01-01') TO ('2026-02-01');
CREATE TABLE partitions.bookings_2026_02 PARTITION OF partitions.bookings
    FOR VALUES FROM ('2026-02-01') TO ('2026-03-01');
CREATE TABLE partitions.bookings_default PARTITION OF partitions.bookings DEFAULT;


-- 3. Миграция данных и сбор статистики
INSERT INTO partitions.bookings (book_ref, book_date, total_amount)
SELECT book_ref, book_date, total_amount FROM bookings;

ANALYZE partitions.bookings;

-- Проверка распределения строк по секциям
SELECT tableoid::regclass AS partition, count(*)
FROM partitions.bookings
GROUP BY partition
ORDER BY partition;


-- 4. Сравнение производительности запросов (EXPLAIN ANALYZE)
-- Запрос 1.1: Фильтр по дате в оригинальной таблице (до секционирования)
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM bookings
WHERE book_date >= '2026-01-01' AND book_date < '2026-02-01';

-- Запрос 1.2: Фильтр по дате в секционированной таблице (partition pruning)
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM partitions.bookings
WHERE book_date >= '2026-01-01' AND book_date < '2026-02-01';

-- Запрос 2: Фильтр не по ключу секционирования (сканирование всех секций)
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM partitions.bookings
WHERE total_amount > 100000;


-- 5. Тестирование DML-операций (INSERT / UPDATE / DELETE)
-- Вставка новой записи (автоматически попадает в bookings_2026_01)
INSERT INTO partitions.bookings (book_ref, book_date, total_amount)
VALUES ('TEST01', '2026-01-15', 5000.00);

-- Обновление записи
UPDATE partitions.bookings SET total_amount = 6000.00 WHERE book_ref = 'TEST01';

-- Удаление тестовой записи
DELETE FROM partitions.bookings WHERE book_ref = 'TEST01';
