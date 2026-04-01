# Performance Report — SQL Murder Mystery

## Overview

This report documents the impact of adding B-tree indexes to the SQL Murder Mystery
database. Eight queries were benchmarked before and after indexing using
`EXPLAIN ANALYZE` in PostgreSQL.

---

## 1. Queries That Improved the Most

### Q6 — Red-haired Tesla drivers (89% faster: 1.418ms → 0.153ms)

This query had the worst selectivity ratio in the dataset: a full Seq Scan across
10,007 rows in `drivers_license` to return only 4 results. The composite index
`idx_license_hair_car ON drivers_license(hair_color, car_make)` allowed the planner
to switch to a Bitmap Index Scan, fetching only 4 matching rows directly. The
`idx_person_license` index then enabled an Index Scan on `person` instead of a
hash table. The query went from a Hash Join of two fully scanned tables to a tight
Nested Loop on 4 rows — the most dramatic improvement of all 8 queries.

### Q3 — Gym check-ins on January 9, 2018 (65% faster: 0.356ms → 0.126ms)

Before indexing, the `get_fit_now_check_in` table (2,703 rows) was fully scanned
and 2,693 rows discarded to find 10 matching rows. The `idx_checkin_date` index
introduced a Bitmap Index Scan that located the 10 matching rows using only 8 heap
blocks — a near-direct lookup. This is a textbook case of a high-discard filter
benefiting from a single-column B-tree index.

### Q1 — Murders in SQL City (Seq Scan → Index Scan, minimal time change)

Although the execution time barely changed (0.103ms → 0.099ms), this query shows
the most structurally clean improvement. The planner abandoned the Seq Scan entirely
in favor of an Index Scan using `idx_crime_city_type`. The table is small (1,228
rows), so wall-clock gains are minimal — but at production scale with millions of
crime reports this index would be critical.

---

## 2. Queries That Showed No Improvement

### Q7 — Interviews mentioning gym or murder (4.279ms → 4.500ms)

This query uses `ILIKE '%gym%'` and `ILIKE '%murder%'` — both with leading wildcards.
A standard B-tree index stores values in sorted order, so it can only accelerate
lookups when the search starts from the left side of the value. A leading `%`
wildcard forces PostgreSQL to check every row regardless. No B-tree index can help
here. The fix would require a GIN index using the `pg_trgm` extension, which supports
arbitrary substring matching. This is outside the scope of this task.

### Q8 — Average income by car make (5.643ms → 5.846ms)

This query joins three large tables and aggregates all rows by car make — it must
touch every row to compute `COUNT`, `AVG`, `MIN`, and `MAX`. Even with indexes on
join columns, the PostgreSQL planner correctly chose to keep Hash Joins because the
result set is large (7,514 rows processed) and building hash tables in memory is
faster than random index lookups at that scale. The planner is making the right
decision here — indexes would only hurt by adding random I/O for a full-table scan.

### Q5 — Facebook events in 2018 (4.419ms → 4.455ms)

The `idx_facebook_date` index was used (Bitmap Index Scan visible in the plan), but
the time did not improve because the query matches 5,025 out of 20,011 rows — about
25% of the table. At that selectivity threshold, the cost of the bitmap lookup plus
heap fetch across 219 blocks approaches the cost of a sequential scan. The index is
still correct to add; it would show stronger gains with a narrower date range filter.

---

## 3. Tradeoffs: Faster Reads vs Slower Writes

Every index added to a table adds overhead to `INSERT`, `UPDATE`, and `DELETE`
operations because PostgreSQL must update the index structure alongside the table data.

For this database the tradeoffs are:

| Index                  | Read Benefit         | Write Cost              |
|------------------------|----------------------|-------------------------|
| idx_crime_city_type    | High (Q1)            | Low — rarely updated    |
| idx_person_license     | Medium (Q2, Q6)      | Low — stable data       |
| idx_checkin_date       | High (Q3)            | Medium — daily inserts  |
| idx_facebook_date      | Low (Q5 no gain)     | Medium — frequent inserts|
| idx_facebook_person    | Unused by planner    | Medium — frequent inserts|
| idx_license_hair_car   | Very High (Q6)       | Low — rarely updated    |

Additional storage cost: each B-tree index typically adds 10–30% of the indexed
column size. For this dataset (small to medium), total index overhead is under 5MB.

---

## 4. Production Recommendation

The following indexes should be kept in production:

**Keep — clear, measurable benefit:**
- `idx_crime_city_type` — turns Q1 into an Index Scan; critical at scale
- `idx_checkin_date` — 65% speedup on Q3; low write cost on a small table
- `idx_license_hair_car` — 89% speedup on Q6; covers a highly selective filter
- `idx_person_license` — enables Index Scan on person in Q6; used by planner

**Keep with monitoring:**
- `idx_facebook_date` — used by planner in Q5 but no wall-clock gain at current
  data volume; would benefit a narrower date filter or larger dataset

**Consider removing:**
- `idx_facebook_person` — not chosen by planner in any tested query; adds write
  overhead to a high-insert table (20,011 rows) with no observed read benefit

**Cannot be fixed with B-tree indexes:**
- Q7 `ILIKE '%...'` — would require `CREATE EXTENSION pg_trgm` and a GIN index
  on the transcript column for meaningful improvement

---

## 5. Final Comparison Table

| Query | Description                  | Before    | After     | Δ        | Verdict              |
|-------|------------------------------|-----------|-----------|----------|----------------------|
| Q1    | Murders in SQL City          | 0.103 ms  | 0.099 ms  | -4%      | ✅ Index Scan        |
| Q2    | People + license details     | 16.269 ms | 13.622 ms | -16%     | ⚠️ Hash Join kept   |
| Q3    | Gym check-ins Jan 9          | 0.356 ms  | 0.126 ms  | -65%     | ✅ Big win           |
| Q4    | Gold members + income        | 1.317 ms  | 1.049 ms  | -20%     | ⚠️ Marginal gain    |
| Q5    | Facebook events 2018         | 4.419 ms  | 4.455 ms  | ~0%      | ⚠️ Low selectivity  |
| Q6    | Red-haired Tesla drivers     | 1.418 ms  | 0.153 ms  | **-89%** | ✅ Best improvement  |
| Q7    | Interviews: gym or murder    | 4.279 ms  | 4.500 ms  | +5%      | ❌ ILIKE limitation  |
| Q8    | Avg income by car make       | 5.643 ms  | 5.846 ms  | +4%      | ❌ Full aggregation  |