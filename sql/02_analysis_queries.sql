use music_store;
CREATE TABLE playlist_track (
	playlist_id INT,
    track_id INT,
    
    PRIMARY KEY(playlist_id, track_id),
    
    FOREIGN KEY(playlist_id)
		REFERENCES playlist(playlist_id)
);

CREATE TABLE track (
    track_id INT PRIMARY KEY,
    name VARCHAR(100),
    album_id INT,
    media_type_id INT,
    genre_id INT,
    composer VARCHAR(100),
    milliseconds INT,
    bytes INT,
    unit_price DECIMAL(10,2),

    FOREIGN KEY (album_id)
        REFERENCES album(album_id),

    FOREIGN KEY (media_type_id)
        REFERENCES media_type(media_type_id),

    FOREIGN KEY (genre_id)
        REFERENCES genre(genre_id)
);

ALTER TABLE playlist_track
ADD FOREIGN KEY (track_id)
REFERENCES track(track_id);

ALTER TABLE album
ADD CONSTRAINT fk_album_artist
FOREIGN KEY (artist_id)
REFERENCES artist(artist_id);

ALTER TABLE invoice
MODIFY COLUMN total DECIMAL(10,2),
ADD CONSTRAINT fk_invoice_customer
FOREIGN KEY (customer_id)
REFERENCES customer(customer_id);

ALTER TABLE invoice_line
MODIFY COLUMN unit_price DECIMAL(10,2),
ADD CONSTRAINT fk_invoice_line_invoice
    FOREIGN KEY (invoice_id)
    REFERENCES invoice(invoice_id),
ADD CONSTRAINT fk_invoice_line_track
    FOREIGN KEY (track_id)
    REFERENCES track(track_id);

SHOW CREATE TABLE invoice;

LOAD DATA INFILE 'C:/ProgramData/MySQL/MySQL Server 8.0/Uploads/album.csv'
INTO TABLE album
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

LOAD DATA INFILE 'C:/ProgramData/MySQL/MySQL Server 8.0/Uploads/employee.csv'
INTO TABLE employee
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\r\n'
IGNORE 1 ROWS
(
 employee_id,
 last_name,
 first_name,
 title,
 @reports_to,
 @ignore_levels,
 @birthdate,
 @hire_date,
 address,
 city,
 state,
 country,
 postal_code,
 phone,
 fax,
 email
)
SET
reports_to = NULLIF(@reports_to,''),
birthdate = STR_TO_DATE(@birthdate,'%d-%m-%Y %H:%i'),
hire_date = STR_TO_DATE(@hire_date,'%d-%m-%Y %H:%i');

ALTER TABLE employee
RENAME COLUMN hiredate TO hire_date;

ALTER TABLE employee
MODIFY COLUMN city VARCHAR(100);

ALTER TABLE employee
MODIFY COLUMN phone VARCHAR(100);

DESC employee;

ALTER TABLE employee
DROP COLUMN levels;

select * from invoice_line;


-- 1. Customer Analytics
WITH customer_spending AS (
    -- Total spending per customer
    SELECT c.customer_id,
           CONCAT(c.first_name,' ',c.last_name) AS customer,
           c.country,
           SUM(i.total) AS total_spent,
           COUNT(i.invoice_id) AS total_orders,
           MAX(i.invoice_date) AS last_purchase
    FROM customer c
    LEFT JOIN invoice i
        ON c.customer_id = i.customer_id
    GROUP BY c.customer_id
),

avg_clv AS (
    -- Average customer lifetime value
    SELECT AVG(total_spent) AS avg_customer_ltv
    FROM customer_spending
),

country_revenue AS (
    -- Revenue per customer by country
    SELECT country,
           SUM(total_spent) /
           COUNT(DISTINCT customer_id) AS revenue_per_customer
    FROM customer_spending
    GROUP BY country
),

customer_type AS (
    -- Repeat vs one-time classification
    SELECT customer_id,
           CASE
               WHEN total_orders = 1 THEN 'One-time'
               WHEN total_orders > 1 THEN 'Repeat'
               ELSE 'No Purchase'
           END AS purchase_type
    FROM customer_spending
),

final_table AS (
    SELECT cs.customer_id,
           cs.customer,
           cs.country,
           cs.total_spent,
           cs.total_orders,
           ct.purchase_type,
           cs.last_purchase,
           cr.revenue_per_customer,
           ac.avg_customer_ltv,

           CASE
               WHEN cs.last_purchase <
                    DATE_SUB(NOW(), INTERVAL 6 MONTH)
               THEN 'Inactive'
               ELSE 'Active'
           END AS customer_status,

           RANK() OVER(ORDER BY cs.total_spent DESC)
           AS spending_rank

    FROM customer_spending cs
    LEFT JOIN customer_type ct
           ON cs.customer_id = ct.customer_id
    LEFT JOIN country_revenue cr
           ON cs.country = cr.country
    CROSS JOIN avg_clv ac
)

SELECT *
FROM final_table
ORDER BY total_spent DESC;


-- Sales & Revenue Analysis
	-- Monthly Revenue Trends for the last two years
SELECT DATE_FORMAT(invoice_date,'%Y-%m') AS month,
       SUM(total) AS revenue
FROM invoice;

	-- Average value of an invoice purchase
SELECT AVG(total) AS avg_invoice_value
FROM invoice;

	-- Payment methods is not available
    
    -- How much revenue does each sales representative contribute?
SELECT e.employee_id,
       CONCAT(e.first_name,' ',e.last_name) AS sales_rep,
       SUM(i.total) AS revenue
FROM employee e
JOIN customer c ON e.employee_id = c.support_rep_id
JOIN invoice i ON c.customer_id = i.customer_id
GROUP BY e.employee_id
ORDER BY revenue DESC;

	-- Which months or quarters have peak music sales?
WITH monthly_sales AS (
    SELECT MONTH(invoice_date) AS month,
           SUM(total) AS month_revenue,
           RANK() OVER (ORDER BY SUM(total) DESC) AS month_rank
    FROM invoice
    GROUP BY MONTH(invoice_date)
),

quarterly_sales AS (
    SELECT QUARTER(invoice_date) AS quarter,
           SUM(total) AS quarter_revenue,
           RANK() OVER (ORDER BY SUM(total) DESC) AS quarter_rank
    FROM invoice
    GROUP BY QUARTER(invoice_date)
)

SELECT 
       m.month,
       m.month_revenue,
       m.month_rank,
       q.quarter,
       q.quarter_revenue,
       q.quarter_rank
FROM monthly_sales m
LEFT JOIN quarterly_sales q
ON CEIL(m.month/3) = q.quarter
ORDER BY m.month;


-- Product and Content Analysis
	-- Which Tracks generated the most revenue
SELECT t.track_id,
	t.name AS track_name,
	SUM(il.unit_price * il.quantity) AS revenue
FROM invoice_line il
JOIN track t
     ON il.track_id = t.track_id
GROUP BY t.track_id
ORDER BY revenue DESC;

	-- Which albums or playlists are most frequently purchased?
SELECT al.album_id,
       al.title,
       SUM(il.quantity) AS total_sold
FROM invoice_line il
JOIN track t ON il.track_id = t.track_id
JOIN album al ON t.album_id = al.album_id
GROUP BY al.album_id
ORDER BY total_sold DESC;

SELECT p.playlist_id,
       p.name,
       COUNT(*) AS purchase_count
FROM invoice_line il
JOIN playlist_track pt
     ON il.track_id = pt.track_id
JOIN playlist p
     ON pt.playlist_id = p.playlist_id
GROUP BY p.playlist_id
ORDER BY purchase_count DESC;

	-- Are there any tracks or albums that have never been purchased?
SELECT t.track_id,
       t.name
FROM track t
LEFT JOIN invoice_line il
       ON t.track_id = il.track_id
WHERE il.track_id IS NULL;

SELECT al.album_id,
       al.title
FROM album al
LEFT JOIN track t
       ON al.album_id = t.album_id
LEFT JOIN invoice_line il
       ON t.track_id = il.track_id
WHERE il.track_id IS NULL;
	-- What is the average price per track across different genres?
SELECT g.genre_id,
       g.name AS genre,
       AVG(t.unit_price) AS avg_track_price
FROM track t
JOIN genre g
     ON t.genre_id = g.genre_id
GROUP BY g.genre_id
ORDER BY avg_track_price DESC;

	-- How many tracks does the store have per genre and how does it correlate with sales?
SELECT g.genre_id,
       g.name AS genre,
       COUNT(t.track_id) AS total_tracks,
       COALESCE(SUM(il.quantity),0) AS total_tracks_sold,
       COALESCE(SUM(il.unit_price * il.quantity),0) AS revenue
FROM genre g
LEFT JOIN track t
       ON g.genre_id = t.genre_id
LEFT JOIN invoice_line il
       ON t.track_id = il.track_id
GROUP BY g.genre_id
ORDER BY revenue DESC;    



-- Artists and Genre Performance
	-- Who are the top 5 highest-grossing artists?
SELECT ar.artist_id,
       ar.name AS artist_name,
       SUM(il.unit_price * il.quantity) AS total_revenue
FROM invoice_line il
JOIN track t
     ON il.track_id = t.track_id
JOIN album al
     ON t.album_id = al.album_id
JOIN artist ar
     ON al.artist_id = ar.artist_id
GROUP BY ar.artist_id
ORDER BY total_revenue DESC
LIMIT 5;

	-- Which music genres are most popular in terms of:
	-- 🔹 Number of tracks sold
    -- 🔹 Total revenue

SELECT g.genre_id,
       g.name AS genre,
       SUM(il.quantity) AS tracks_sold
FROM invoice_line il
JOIN track t
     ON il.track_id = t.track_id
JOIN genre g
     ON t.genre_id = g.genre_id
GROUP BY g.genre_id
ORDER BY tracks_sold DESC;

SELECT g.genre_id,
       g.name AS genre,
       SUM(il.unit_price * il.quantity) AS total_revenue
FROM invoice_line il
JOIN track t
     ON il.track_id = t.track_id
JOIN genre g
     ON t.genre_id = g.genre_id
GROUP BY g.genre_id
ORDER BY total_revenue DESC;

	-- Are certain genres more popular in specific countries?
SELECT i.billing_country AS country,
       g.name AS genre,
       SUM(il.quantity) AS tracks_sold,
       SUM(il.unit_price * il.quantity) AS revenue
FROM invoice_line il
JOIN invoice i
     ON il.invoice_id = i.invoice_id
JOIN track t
     ON il.track_id = t.track_id
JOIN genre g
     ON t.genre_id = g.genre_id
GROUP BY i.billing_country, g.genre_id
ORDER BY country, revenue DESC;


--  Employee & Operational Efficiency
	-- Which employees (support representatives) are managing the highest-spending customers?
SELECT e.employee_id,
       CONCAT(e.first_name,' ',e.last_name) AS employee_name,
       SUM(i.total) AS total_customer_spending
FROM employee e
JOIN customer c
     ON e.employee_id = c.support_rep_id
JOIN invoice i
     ON c.customer_id = i.customer_id
GROUP BY e.employee_id
ORDER BY total_customer_spending DESC;

	-- What is the average number of customers per employee?
SELECT AVG(customer_count) AS avg_customers_per_employee
FROM (
    SELECT support_rep_id,
           COUNT(*) AS customer_count
    FROM customer
    GROUP BY support_rep_id
) t;

	-- Which employee regions bring in the most revenue?
SELECT e.country AS employee_region,
       SUM(i.total) AS total_revenue
FROM employee e
JOIN customer c
     ON e.employee_id = c.support_rep_id
JOIN invoice i
     ON c.customer_id = i.customer_id
GROUP BY e.country
ORDER BY total_revenue DESC;


-- Geographic trends
	-- Which countries or cities have the highest number of customers?
-- Countries
SELECT country,
       COUNT(*) AS total_customers
FROM customer
GROUP BY country
ORDER BY total_customers DESC;

-- Cities
SELECT city,
       COUNT(*) AS total_customers
FROM customer
GROUP BY city
ORDER BY total_customers DESC;

	-- How does revenue vary by region?
SELECT billing_country AS region,
       SUM(total) AS total_revenue
FROM invoice
GROUP BY billing_country
ORDER BY total_revenue DESC;

	-- Are there any underserved geographic regions (high users, low sales)?
SELECT c.country,
       COUNT(DISTINCT c.customer_id) AS total_customers,
       COALESCE(SUM(i.total),0) AS total_revenue,
       COALESCE(SUM(i.total),0) / COUNT(DISTINCT c.customer_id)
           AS revenue_per_customer
FROM customer c
LEFT JOIN invoice i
       ON c.customer_id = i.customer_id
GROUP BY c.country
ORDER BY total_customers DESC, revenue_per_customer ASC;


-- 7. Customer Retention & Purchase Patterns
	-- What is the distribution of purchase frequency per customer?
SELECT customer_id,
       COUNT(invoice_id) AS purchase_count
FROM invoice
GROUP BY customer_id
ORDER BY purchase_count DESC;

	-- How long is the average time between customer purchases?
SELECT customer_id,
       AVG(days_between) AS avg_days_between_purchases
FROM (
    SELECT customer_id,
           DATEDIFF(
               invoice_date,
               LAG(invoice_date) OVER (
                   PARTITION BY customer_id
                   ORDER BY invoice_date
               )
           ) AS days_between
    FROM invoice
) t
WHERE days_between IS NOT NULL
GROUP BY customer_id;

	-- What percentage of customers purchase tracks from more than one genre?
SELECT
ROUND(
    100 *
    COUNT(*) /
    (SELECT COUNT(DISTINCT customer_id) FROM customer),
    2
) AS percentage_multi_genre_customers
FROM (
    SELECT i.customer_id
    FROM invoice i
    JOIN invoice_line il
         ON i.invoice_id = il.invoice_id
    JOIN track t
         ON il.track_id = t.track_id
    GROUP BY i.customer_id
    HAVING COUNT(DISTINCT t.genre_id) > 1
) x;

-- 8. Operational Optimization
	-- What are the most common combinations of tracks purchased together?
SELECT a.track_id AS track_1,
       b.track_id AS track_2,
       COUNT(*) AS times_purchased_together
FROM invoice_line a
JOIN invoice_line b
     ON a.invoice_id = b.invoice_id
    AND a.track_id < b.track_id
GROUP BY a.track_id, b.track_id
ORDER BY times_purchased_together DESC;

	-- Are there pricing patterns that lead to higher or lower sales?
SELECT t.unit_price,
       SUM(il.quantity) AS total_quantity_sold,
       SUM(il.unit_price * il.quantity) AS total_revenue
FROM invoice_line il
JOIN track t
     ON il.track_id = t.track_id
GROUP BY t.unit_price
ORDER BY t.unit_price;

	-- Which media types (e.g., MPEG, AAC) are declining or increasing in usage?
SELECT DATE_FORMAT(i.invoice_date,'%Y-%m') AS month,
       m.name AS media_type,
       SUM(il.quantity) AS usage_count
FROM invoice_line il
JOIN invoice i
     ON il.invoice_id = i.invoice_id
JOIN track t
     ON il.track_id = t.track_id
JOIN media_type m
     ON t.media_type_id = m.media_type_id
GROUP BY month, m.media_type_id
ORDER BY month, usage_count DESC;
