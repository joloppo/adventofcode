-- Day 1, part 1: multiply the 3 most frequent IDs of the input.
-- Input path from the environment: INPUT=../inputs/01_01.txt duckdb -c ".read day1.sql"
-- A tie in count keeps the lower ID, as in asm/src/day1.s.

SELECT product(id)::BIGINT AS answer
FROM (
    SELECT id
    FROM read_csv(getenv('INPUT'), columns = {'id': 'INTEGER'}, header = false)
    GROUP BY id
    ORDER BY count(*) DESC, id
    LIMIT 3
);
