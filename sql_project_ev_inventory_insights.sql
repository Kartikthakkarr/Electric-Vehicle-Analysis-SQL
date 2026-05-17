drop database  if exists ev_analysis;

CREATE DATABASE ev_analysis;
USE ev_analysis;

DROP TABLE IF EXISTS electric_vehicles;

CREATE TABLE electric_vehicles (
    id INT AUTO_INCREMENT PRIMARY KEY,
    brand VARCHAR(100),
    model VARCHAR(100),
    top_speed_kmh INT,
    battery_capacity_kwh DECIMAL(10,2),
    battery_type VARCHAR(50),
    range_km INT,
    acceleration_0_100 DECIMAL(10,2),
    drivetrain VARCHAR(50),
    price DECIMAL(15,2) DEFAULT 0.00,
    charging_time_hours DECIMAL(10,2) DEFAULT 0.00 -- Added back with a default
);

UPDATE electric_vehicles 
SET charging_time_hours = ROUND(battery_capacity_kwh / 11, 1) 
WHERE charging_time_hours = 0;

LOAD DATA INFILE "C:/ProgramData/MySQL/MySQL Server 8.0/Uploads/electric_vehicles_spec_2025.csv"
INTO TABLE electric_vehicles
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\r\n' 
IGNORE 1 ROWS
-- List EVERY column in the CSV order here:
(brand, model, top_speed_kmh, battery_capacity_kwh, battery_type, @dummy_cells, @dummy_torque, @dummy_eff, range_km, acceleration_0_100, @dummy_fastcharge, @dummy_port, @dummy_tow, @dummy_cargo, @dummy_seats, drivetrain, @dummy_segment, @dummy_len, @dummy_wid, @dummy_height, @dummy_body, @dummy_url)
SET id = NULL, price = 0.00; 

-- 5. Final Verification
SET GLOBAL local_infile = 1;

select * from electric_vehicles ; 

SELECT COUNT(*) FROM electric_vehicles; 

drop table if exists ev_staging;

CREATE TABLE ev_staging LIKE electric_vehicles;

INSERT INTO ev_staging SELECT * FROM electric_vehicles;

-- 4. Re-populate the staging table
TRUNCATE TABLE ev_staging;

SET SQL_SAFE_UPDATES = 0;

UPDATE ev_staging SET brand = TRIM(brand);

SELECT COUNT(*) FROM ev_staging WHERE range_km IS NULL OR range_km = 50;

ALTER TABLE ev_staging ADD COLUMN price_segment VARCHAR(20);

UPDATE ev_staging 
SET price_segment = CASE 
    WHEN price < 30000 THEN 'Budget'
    WHEN price BETWEEN 30000 AND 60000 THEN 'Mid-Range'
    ELSE 'Luxury'
END;

/*1.Brand Price-Point Analysis:*/
SELECT brand, COUNT(*) AS models_offered, 
       MIN(price) AS min_price, AVG(price) AS avg_price, MAX(price) AS max_price
FROM ev_staging GROUP BY brand ORDER BY avg_price DESC;

/*2.Top 5 Premium Models*/
SELECT brand, model, price, 
       ROUND(price - (SELECT AVG(price) FROM ev_staging), 2) AS diff_from_avg
FROM ev_staging ORDER BY price DESC LIMIT 5;

/*3.Price Segment Distribution*/
SELECT price_segment, COUNT(*) AS total_count, 
       ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM ev_staging), 2) AS market_share_pct
FROM ev_staging GROUP BY price_segment;

/*4.Battery Efficiency Leaderboard*/
SELECT brand, model, range_km, battery_capacity_kwh, 
       ROUND(range_km / battery_capacity_kwh, 2) AS km_per_kwh
FROM ev_staging WHERE battery_capacity_kwh > 0
ORDER BY km_per_kwh DESC;

/*5.The "Fastest Chargers*/
SELECT brand, model, charging_time_hours, range_km,
       ROUND(range_km / charging_time_hours, 2) AS range_added_per_hour
FROM ev_staging ORDER BY range_added_per_hour DESC LIMIT 10;

/*6.High-Performance Outliers*/
SELECT brand, model, top_speed_kmh, acceleration_0_100
FROM ev_staging WHERE top_speed_kmh > 200 AND acceleration_0_100 < 4;

/*7.Rank by Range within Brand*/
SELECT brand, model, range_km,
       DENSE_RANK() OVER(PARTITION BY brand ORDER BY range_km DESC) AS range_rank
FROM ev_staging;

/*8.Brand Market Share by Value*/
SELECT brand, SUM(price) AS brand_revenue_potential,
       ROUND(SUM(price) * 100 / SUM(SUM(price)) OVER(), 2) AS pct_of_total_market_value
FROM ev_staging GROUP BY brand;

/*9.Above Average Range Flag*/
SELECT brand, model, range_km,
       AVG(range_km) OVER(PARTITION BY brand) AS brand_avg_range,
       CASE WHEN range_km > AVG(range_km) OVER(PARTITION BY brand) THEN 'Above Brand Avg' ELSE 'Below Brand Avg' END AS performance_status
FROM ev_staging;

/*10.The "Best Value" Commuter*/
SELECT brand, model, price, range_km 
FROM ev_staging WHERE price < 40000 AND range_km > 300
ORDER BY price ASC;

/*11.Charging Speed vs. Acceleration*/
SELECT brand, model, acceleration_0_100, charging_time_hours
FROM ev_staging WHERE acceleration_0_100 < 6 AND charging_time_hours < 8;

/*12.Detecting Logical Errors*/
SELECT * FROM ev_staging WHERE top_speed_kmh > 100 AND range_km < 250;

/*13.Identifying Brands with Limited Variety*/
SELECT brand, COUNT(*) as model_count 
FROM ev_staging GROUP BY brand HAVING model_count = 1;

/*14.Segment Averages*/
SELECT price_segment, 
       AVG(range_km) as avg_range, AVG(acceleration_0_100) as avg_accel, 
       AVG(charging_time_hours) as avg_charge, COUNT(*) as count
FROM ev_staging GROUP BY price_segment;

/* TRANSFORMATION LAYER
   The following block handles data enrichment.
   1. It estimates missing price data based on battery and range specs.
   2. It categorizes vehicles into market segments (Budget, Mid-Range, Luxury).
*/

-- Enable updates
SET SQL_SAFE_UPDATES = 0;

-- 1. Estimate missing prices (Adjusting the formula for realism)
UPDATE electric_vehicles 
SET price = (battery_capacity_kwh * 600) + (range_km * 50)
WHERE price IS NULL OR price = 0;

-- 2. Fill the price_segment column
UPDATE ev_staging
SET price_segment = CASE 
    WHEN price < 40000 THEN 'Budget'
    WHEN price BETWEEN 40000 AND 75000 THEN 'Mid-Range'
    ELSE 'Luxury'
END;

-- 3. Verify the work
SELECT price_segment, COUNT(*) FROM ev_staging GROUP BY price_segment;

-- Check results
SELECT price_segment, COUNT(*) FROM ev_staging GROUP BY price_segment;

-- 15. The "Goldilocks" Brand
SELECT brand, COUNT(*) as mid_range_count
FROM ev_staging
WHERE price_segment = 'Mid-Range'
GROUP BY brand 
ORDER BY mid_range_count DESC 
LIMIT 1;

SELECT price_segment, COUNT(*) 
FROM ev_staging
GROUP BY price_segment;

/*16.View for Data Visualization*/

-- Disable safe mode first
SET SQL_SAFE_UPDATES = 0;

DROP VIEW IF EXISTS vw_ev_dashboard_data;

CREATE VIEW vw_ev_dashboard_data AS
SELECT 
    id, 
    brand, 
    model, 
    range_km, 
    price, 
    price_segment, 
    -- Use NULLIF to prevent division by zero errors
    ROUND(range_km / NULLIF(price, 0), 4) as value_score
FROM ev_staging;

-- Test the view
SELECT * FROM vw_ev_dashboard_data LIMIT 10;

select user;
