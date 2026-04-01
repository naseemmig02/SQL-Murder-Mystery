# explain_baseline.md — Before Indexing

> Run each query with `EXPLAIN ANALYZE` and paste the output below.
>
> **Connect:** `docker exec -it murder_db psql -U postgres -d murder_mystery`

---

## Q1 — All murders in SQL City

**Execution Time:** 0.103 ms
**Scan Type:** Seq Scan
**Notes:** Scans all 1,228 rows in crime_scene_report and discards 1,225 to find 3 matching rows. Small table so the time is low, but the full scan is unnecessary — a composite index on (city, type) would allow a direct lookup.
```
 Sort  (cost=34.43..34.44 rows=1 width=53) (actual time=0.081..0.082 rows=3 loops=1)
   Sort Key: date DESC
   Sort Method: quicksort  Memory: 25kB
   ->  Seq Scan on crime_scene_report  (cost=0.00..34.42 rows=1 width=53) (actual time=0.007..0.067 rows=3 loops=1)
         Filter: ((city = 'SQL City'::text) AND (type = 'murder'::text))
         Rows Removed by Filter: 1225
 Planning Time: 0.290 ms
 Execution Time: 0.103 ms
```

---

## Q2 — People with their driver's license details

**Execution Time:** 16.269 ms
**Scan Type:** Seq Scan on both person and drivers_license
**Notes:** This is the slowest query. Both tables are fully scanned (10,011 and 10,007 rows respectively) and joined with a Hash Join on person.license_id = drivers_license.id. An index on person.license_id would allow the planner to use an Index Scan instead of loading both tables into memory.
```
 Sort  (cost=1215.75..1240.78 rows=10011 width=60) (actual time=15.608..15.972 rows=10006 loops=1)
   Sort Key: p.name
   Sort Method: quicksort  Memory: 1456kB
   ->  Hash Join  (cost=328.16..550.56 rows=10011 width=60) (actual time=2.340..4.578 rows=10006 loops=1)
         Hash Cond: (p.license_id = dl.id)
         ->  Seq Scan on person p  (cost=0.00..196.11 rows=10011 width=36) (actual time=0.002..0.487 rows=10011 loops=1)
         ->  Hash  (cost=203.07..203.07 rows=10007 width=32) (actual time=2.290..2.291 rows=10007 loops=1)
               Buckets: 16384  Batches: 1  Memory Usage: 793kB
               ->  Seq Scan on drivers_license dl  (cost=0.00..203.07 rows=10007 width=32) (actual time=0.002..0.845 rows=10007 loops=1)
 Planning Time: 0.560 ms
 Execution Time: 16.269 ms
```

---

## Q3 — Gym members who checked in on January 9, 2018

**Execution Time:** 0.356 ms
**Scan Type:** Seq Scan on both get_fit_now_check_in and get_fit_now_member
**Notes:** The check_in table is fully scanned (2,703 rows) and 2,693 are discarded by the date filter to find 10 matching rows. An index on check_in_date would allow a direct lookup. The member table (184 rows) is small enough that a Seq Scan is acceptable there.
```
 Sort  (cost=58.12..58.14 rows=10 width=28) (actual time=0.304..0.306 rows=10 loops=1)
   Sort Key: ci.check_in_time
   Sort Method: quicksort  Memory: 25kB
   ->  Hash Join  (cost=6.14..57.95 rows=10 width=28) (actual time=0.158..0.256 rows=10 loops=1)
         Hash Cond: (ci.membership_id = m.id)
         ->  Seq Scan on get_fit_now_check_in ci  (cost=0.00..51.79 rows=10 width=14) (actual time=0.016..0.110 rows=10 loops=1)
               Filter: (check_in_date = 20180109)
               Rows Removed by Filter: 2693
         ->  Hash  (cost=3.84..3.84 rows=184 width=26) (actual time=0.121..0.121 rows=184 loops=1)
               Buckets: 1024  Batches: 1  Memory Usage: 19kB
               ->  Seq Scan on get_fit_now_member m  (cost=0.00..3.84 rows=184 width=26) (actual time=0.007..0.028 rows=184 loops=1)
 Planning Time: 0.980 ms
 Execution Time: 0.356 ms
```

---

## Q4 — Gold gym members and their income

**Execution Time:** 1.317 ms
**Scan Type:** Seq Scan on person and get_fit_now_member; Index Scan on income (via PK)
**Notes:** The income table is already efficiently accessed via its primary key (ssn). The Seq Scan on person (10,011 rows) is the main cost — an index on person.id would help. The get_fit_now_member scan (184 rows) is acceptable given the small table size.
```
 Sort  (cost=262.88..263.00 rows=51 width=24) (actual time=1.264..1.268 rows=49 loops=1)
   Sort Key: i.annual_income DESC
   Sort Method: quicksort  Memory: 28kB
   ->  Nested Loop  (cost=5.43..261.43 rows=51 width=24) (actual time=0.050..1.237 rows=49 loops=1)
         ->  Hash Join  (cost=5.15..239.48 rows=68 width=24) (actual time=0.042..1.065 rows=68 loops=1)
               Hash Cond: (p.id = m.person_id)
               ->  Seq Scan on person p  (cost=0.00..196.11 rows=10011 width=8) (actual time=0.002..0.558 rows=10011 loops=1)
               ->  Hash  (cost=4.30..4.30 rows=68 width=24) (actual time=0.028..0.029 rows=68 loops=1)
                     Buckets: 1024  Batches: 1  Memory Usage: 12kB
                     ->  Seq Scan on get_fit_now_member m  (cost=0.00..4.30 rows=68 width=24) (actual time=0.005..0.018 rows=68 loops=1)
                           Filter: (membership_status = 'gold'::text)
                           Rows Removed by Filter: 116
         ->  Index Scan using income_pkey on income i  (cost=0.28..0.32 rows=1 width=8) (actual time=0.002..0.002 rows=1 loops=68)
               Index Cond: (ssn = p.ssn)
 Planning Time: 0.502 ms
 Execution Time: 1.317 ms
```

---

## Q5 — People who attended Facebook events in 2018

**Execution Time:** 4.419 ms
**Scan Type:** Seq Scan on both facebook_event_checkin and person
**Notes:** The facebook_event_checkin table (20,011 rows) is fully scanned and 14,986 rows are discarded by the date range filter — only 5,025 match. This is a strong optimization target: an index on date would dramatically reduce the rows examined. The Seq Scan on person (10,011 rows) is also a candidate for indexing on person_id.
```
 Sort  (cost=1159.80..1172.27 rows=4987 width=63) (actual time=4.011..4.239 rows=5025 loops=1)
   Sort Key: fe.date DESC
   Sort Method: quicksort  Memory: 723kB
   ->  Hash Join  (cost=321.25..853.50 rows=4987 width=63) (actual time=1.595..3.071 rows=5025 loops=1)
         Hash Cond: (fe.person_id = p.id)
         ->  Seq Scan on facebook_event_checkin fe  (cost=0.00..519.16 rows=4987 width=53) (actual time=0.007..0.943 rows=5025 loops=1)
               Filter: ((date >= 20180101) AND (date <= 20181231))
               Rows Removed by Filter: 14986
         ->  Hash  (cost=196.11..196.11 rows=10011 width=18) (actual time=1.542..1.542 rows=10011 loops=1)
               Buckets: 16384  Batches: 1  Memory Usage: 639kB
               ->  Seq Scan on person p  (cost=0.00..196.11 rows=10011 width=18) (actual time=0.002..0.548 rows=10011 loops=1)
 Planning Time: 0.447 ms
 Execution Time: 4.419 ms
```

---

## Q6 — Red-haired Tesla drivers

**Execution Time:** 1.418 ms
**Scan Type:** Seq Scan on both drivers_license and person
**Notes:** The drivers_license table (10,007 rows) is fully scanned and 10,003 rows are discarded to find just 4 matching rows. This is the worst selectivity ratio in the dataset — a composite index on (hair_color, car_make) would turn this into a near-instant lookup.
```
 Sort  (cost=475.54..475.54 rows=2 width=40) (actual time=1.391..1.393 rows=4 loops=1)
   Sort Key: p.name
   Sort Method: quicksort  Memory: 25kB
   ->  Hash Join  (cost=253.13..475.53 rows=2 width=40) (actual time=0.976..1.375 rows=4 loops=1)
         Hash Cond: (p.license_id = dl.id)
         ->  Seq Scan on person p  (cost=0.00..196.11 rows=10011 width=18) (actual time=0.002..0.471 rows=10011 loops=1)
         ->  Hash  (cost=253.10..253.10 rows=2 width=30) (actual time=0.495..0.495 rows=4 loops=1)
               Buckets: 1024  Batches: 1  Memory Usage: 9kB
               ->  Seq Scan on drivers_license dl  (cost=0.00..253.10 rows=2 width=30) (actual time=0.057..0.489 rows=4 loops=1)
                     Filter: ((hair_color = 'red'::text) AND (car_make = 'Tesla'::text))
                     Rows Removed by Filter: 10003
 Planning Time: 0.428 ms
 Execution Time: 1.418 ms
```

---

## Q7 — Interview transcripts mentioning the gym or murder

**Execution Time:** 4.279 ms
**Scan Type:** Seq Scan on interview; Index Scan on person (via PK)
**Notes:** The ILIKE '%gym%' and ILIKE '%murder%' filters use leading wildcards, which means a standard B-tree index cannot be used — a full Seq Scan on interview is unavoidable. The person lookup is already efficient via the primary key index. This query cannot be meaningfully optimized without a full-text search index (e.g., GIN with pg_trgm), which is outside the scope of this task.
```
 Nested Loop  (cost=0.29..134.17 rows=1 width=61) (actual time=0.239..4.255 rows=4 loops=1)
   ->  Seq Scan on interview i  (cost=0.00..125.86 rows=1 width=51) (actual time=0.234..4.244 rows=4 loops=1)
         Filter: ((transcript ~~* '%gym%'::text) OR (transcript ~~* '%murder%'::text))
         Rows Removed by Filter: 4987
   ->  Index Scan using person_pkey on person p  (cost=0.29..8.30 rows=1 width=18) (actual time=0.002..0.002 rows=1 loops=4)
         Index Cond: (id = i.person_id)
 Planning Time: 1.447 ms
 Execution Time: 4.279 ms
```

---

## Q8 — Average income by car make

**Execution Time:** 5.643 ms
**Scan Type:** Seq Scan on all three tables (person, income, drivers_license)
**Notes:** A three-way join with full aggregation. All three large tables are scanned completely. The two Hash Joins build hash tables in memory (567kB + 358kB). Indexes on person.license_id and person.ssn would help the join lookups, though the planner may still prefer hash joins for large result sets.
```
 Sort  (cost=870.23..870.39 rows=65 width=55) (actual time=5.552..5.556 rows=64 loops=1)
   Sort Key: (round(avg(i.annual_income), 0)) DESC
   Sort Method: quicksort  Memory: 29kB
   ->  HashAggregate  (cost=867.30..868.27 rows=65 width=55) (actual time=5.501..5.517 rows=64 loops=1)
         Group Key: dl.car_make
         Batches: 1  Memory Usage: 32kB
         ->  Hash Join  (cost=531.22..773.36 rows=7515 width=11) (actual time=2.444..4.722 rows=7514 loops=1)
               Hash Cond: (p.license_id = dl.id)
               ->  Hash Join  (cost=203.06..425.47 rows=7515 width=8) (actual time=0.879..2.408 rows=7514 loops=1)
                     Hash Cond: (p.ssn = i.ssn)
                     ->  Seq Scan on person p  (cost=0.00..196.11 rows=10011 width=8) (actual time=0.002..0.450 rows=10011 loops=1)
                     ->  Hash  (cost=109.14..109.14 rows=7514 width=8) (actual time=0.850..0.851 rows=7514 loops=1)
                           Buckets: 8192  Batches: 1  Memory Usage: 358kB
                           ->  Seq Scan on income i  (cost=0.00..109.14 rows=7514 width=8) (actual time=0.005..0.355 rows=7514 loops=1)
               ->  Hash  (cost=203.07..203.07 rows=10007 width=11) (actual time=1.522..1.522 rows=10007 loops=1)
                     Buckets: 16384  Batches: 1  Memory Usage: 567kB
                     ->  Seq Scan on drivers_license dl  (cost=0.00..203.07 rows=10007 width=11) (actual time=0.002..0.720 rows=10007 loops=1)
 Planning Time: 0.472 ms
 Execution Time: 5.643 ms
```

---

## Summary Table

| Query | Description                     | Execution Time | Scan Type            | Optimization Target?       |
|-------|---------------------------------|----------------|----------------------|----------------------------|
| Q1    | Murders in SQL City             | 0.103 ms       | Seq Scan             | ✅ Yes                     |
| Q2    | People + license details        | 16.269 ms      | Seq Scan × 2         | ✅ Yes — slowest query     |
| Q3    | Gym check-ins Jan 9             | 0.356 ms       | Seq Scan × 2         | ✅ Yes                     |
| Q4    | Gold members + income           | 1.317 ms       | Seq Scan + Index Scan| ✅ Partial                 |
| Q5    | Facebook events 2018            | 4.419 ms       | Seq Scan × 2         | ✅ Yes                     |
| Q6    | Red-haired Tesla drivers        | 1.418 ms       | Seq Scan × 2         | ✅ Yes — worst selectivity |
| Q7    | Interviews: gym or murder       | 4.279 ms       | Seq Scan + Index Scan| ❌ ILIKE blocks B-tree     |
| Q8    | Avg income by car make          | 5.643 ms       | Seq Scan × 3    