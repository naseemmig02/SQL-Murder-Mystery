-- indexes.sql
-- Run with:
-- docker exec -i murder_db psql -U postgres -d murder_mystery < indexes.sql
 
-- Q1: Composite index on city + type — turns Seq Scan into direct Index Scan
CREATE INDEX idx_crime_city_type  ON crime_scene_report(city, type);
 
-- Q2, Q4, Q6, Q8: person.license_id is a join column used across 4 queries
CREATE INDEX idx_person_license   ON person(license_id);
 
-- Q3: Exact date equality filter — Bitmap Index Scan replaces full Seq Scan
CREATE INDEX idx_checkin_date     ON get_fit_now_check_in(check_in_date);
 
-- Q5: Range filter on date (BETWEEN) — B-tree handles range queries well
CREATE INDEX idx_facebook_date    ON facebook_event_checkin(date);
 
-- Q5: Join column on large table (20,011 rows)
CREATE INDEX idx_facebook_person  ON facebook_event_checkin(person_id);
 
-- Q6: Two equality filters — composite index covers both at once
--     hair_color listed first as it has slightly higher selectivity
CREATE INDEX idx_license_hair_car ON drivers_license(hair_color, car_make);