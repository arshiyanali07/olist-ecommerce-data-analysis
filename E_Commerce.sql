-- ============================================================
-- OLIST E-COMMERCE DATA ANALYST PROJECT
-- COMPLETE SQL SCRIPT
--
-- IMPORTANT EXECUTION ORDER:
-- 1) Run SECTION A in pgAdmin BEFORE running Python CSV ingestion.
-- 2) Run Python CSV ingestion in Jupyter Notebook.
-- 3) Run SECTION B onward in pgAdmin AFTER ingestion finishes.
-- ============================================================


-- ============================================================
-- SECTION A: DROP OLD VIEWS BEFORE PYTHON DATA INGESTION
-- ============================================================

DROP VIEW IF EXISTS public.vw_product_summary;
DROP VIEW IF EXISTS public.vw_order_summary;


--- Checking Data Types
select table_name,column_name,data_type
from information_schema.columns
where table_schema ='public';

--- Checking number of records each table
select 'order' as Table_Name, count(*) as Total_Rows from olist_orders_dataset
union all
select 'customers', count(*) from olist_customers_dataset
union all
select 'category_translation', count(*) from product_category_name_translation
union all
select 'geolocation' ,count(*) from olist_geolocation_dataset
union all
select 'order_payments' ,count(*) from olist_order_payments_dataset
union all
select 'order_items' ,count(*) from olist_order_items_dataset
union all
select 'order_reviews' ,count(*) from olist_order_reviews_dataset
union all
select 'products' ,count(*) from olist_products_dataset
union all
select 'sellers' ,count(*) from olist_sellers_dataset;

select count(distinct(customer_unique_id)) from olist_customers_dataset limit 10;

--- Check missing values

select * from olist_orders_dataset limit 2; 
select count(*) as total,
count(*)filter (where order_id is null) as missing_order_id,
count(*)filter (where customer_id is null) as missing_customer_id,
count(*)filter (where order_status is null) as missing_order_status,
count(*)filter (where order_purchase_timestamp is null) as missing_orderpurchase_timestamp,
count(*)filter (where order_approved_at is null) as missing_order_approved_at,
count(*)filter (where order_delivered_carrier_date is null) as missing_order_delivered_carrier_date ,
count(*)filter (where order_delivered_customer_date is null) as missing_order_delivered_customer_date,
count(*)filter (where order_estimated_delivery_date is null) as missing_estimate_delivery_date 
from olist_orders_dataset;

select 
   count(*) as total_rows,
   count(*) filter (where product_id is null) as missing_product_id,
   count(*) filter (where seller_id is null) as missing_seller_id,
   count(*) filter (where price is null) as missing_price,
   count(*) filter (where freight_value is null) as missing_freight_value
  from olist_order_items_dataset;

  --- Check order status distribution
select order_status ,count(*) from olist_orders_dataset group by order_status;

--- validate delivery timestamp

select count(*) as invalid_delivery_records 
from olist_orders_dataset
where order_delivered_customer_date < order_delivered_carrier_date
or order_delivered_carrier_date  < order_purchase_timestamp ;

--- check duplicate pk 

select order_id,count(*) as record_count
from  olist_orders_dataset
group by order_id
having count(*) >1;

--- order summray  view

create or Replace View vw_order_summary as

With item_summary as(
    -- aggregate order items at order level 
	select 
	    order_id,
	    count(*) as total_items,
	    count(distinct product_id ) as unique_products,
	    count(distinct seller_id ) as unique_sellers,
	    sum(price) as item_revenue,
	    sum(freight_value) as total_freight
    from olist_order_items_dataset 
   group by order_id
),

payment_summary as (
    -- Aggegate payment  records at order level 
	select
	    order_id,
		Sum(payment_value) As total_payment,
		Count(*) As payment_records,

		STRING_AGG(
            Distinct payment_type,
			',' Order By payment_type
		) AS payment_method
		From olist_order_payments_dataset
		Group By order_id
),
review_summary as(
    -- Aggegate review at order level 
	select
	order_id,
	ROUND(avg(review_score)::NUMERIC,2) as avg_review_score,
	count(*) as total_reviews
	from olist_order_reviews_dataset 
	group by order_id	
),

order_cleaned as (
    -- convert text date columns into TIMESTAMP
	select
	order_id,
	customer_id,
	order_status,

	nullif (order_purchase_timestamp, '')::TIMESTAMP
	as order_purchase_timestamp,

	nullif (order_approved_at, '')::TIMESTAMP
	as order_approved_at,

	nullif (order_delivered_carrier_date, '')::TIMESTAMP
	AS order_delivered_carrier_date,

	nullif (order_delivered_customer_date, '')::TIMESTAMP
	as order_delivered_customer_date,
	nullif (order_estimated_delivery_date, '')::TIMESTAMP
	as order_estimated_delivery_date

	from olist_orders_dataset	
)

select 
    -- order information
	o.order_id,
	o.customer_id,

	--Customer information

	c.customer_unique_id,
	c.customer_city,
	c.customer_state,

	-- Order Status Date

	o.order_status,
	o.order_purchase_timestamp,
	o.order_approved_at, 
	o.order_delivered_customer_date,
	order_delivered_carrier_date,
	o.order_estimated_delivery_date,

	-- Item information
-- colaesce if any columns have null value avaiable then coalesce return zero value
	coalesce(i.total_items,0) as total_items,
	coalesce(i.unique_products,0) as unique_products,
	coalesce(i.unique_sellers,0) as unique_sellers,

	-- Revenue and Freight

	coalesce(i.item_revenue,0) as item_revenue,
	coalesce(i.total_freight,0) as total_freight,

	coalesce(i.item_revenue,0) 
	    + coalesce(i.total_freight,0) as order_value,

	-- Payment information
	p.total_payment,
	p.payment_records,
	p.payment_method,

	-- Review Information
	r.avg_review_score,
	coalesce(r.total_reviews,0) as  total_reviews,

	-- Delivery perfomance classification
	case
	    when o.order_status <> 'delivered'
		    then 'Not Delivered'
		
		when o.order_delivered_customer_date is null 
		or o.order_estimated_delivery_date is null 
		    then'Delivery Date Missing'

		when o.order_delivered_customer_date 
		<= o.order_estimated_delivery_date
		    then 'On Time'
		else 'Late'

	end as delivery_status,

	-- Calculate delivery time in days
	case
	    when o.order_status ='delivered'
		and  o.order_delivered_customer_date is not null
		and o.order_purchase_timestamp is not null
		and (
		o.order_delivered_customer_date >= o.order_purchase_timestamp
		)
		and (
		o.order_delivered_carrier_date is null
		or o.order_delivered_carrier_date >=o.order_purchase_timestamp
		)
		and( 
		    o.order_delivered_carrier_date is null
			or o.order_delivered_customer_date >= o.order_delivered_carrier_date
		)

		then ROUND(
		(
		extract(
		    	EPOCH FROM(
				o.order_delivered_customer_date
				- o.order_purchase_timestamp
				)
		) / 86400.0
		
		)::NUMERIC,
		2

		)
		else null
	end as delivery_days

from order_cleaned o
left join olist_customers_dataset  c 
    on o.customer_id = c.customer_id

left join item_summary i 
    on o.order_id = i.order_id

left join  payment_summary p
   on o.order_id = p.order_id

left join review_summary r
    on o.order_id = r.order_id;


SELECT 
    COUNT(*) AS total_rows,
	COUNT(DISTINCT order_id) as unique_orders
from vw_order_summary;

SELECT * 
from vw_order_summary LIMIT 10; 

--- Product summary view 

Create Or Replace VIEW vw_product_summary AS

SELECT 
    -- order item information 
	oi.order_id,
	oi.order_item_id,

	-- Customer information 
	o.customer_id,
	c.customer_unique_id,
	c.customer_city,
	c.customer_state,

	-- order information
	o.order_status,

	NULLIF(o.order_purchase_timestamp, '')::TIMESTAMP
	AS order_purchase_timestamp,

	NULLIF (o.order_delivered_customer_date, '')::TIMESTAMP
	AS order_delivered_customer_date,

	NULLIF (o.order_estimated_delivery_date,'')::TIMESTAMP
	AS order_estimated_delivery_date,

	-- Product information
	oi.product_id,
	p.product_category_name,

	COALESCE (
	    t.product_category_name_english,
		p.product_category_name,
		'unknown'
	) AS category_name,

	p.product_weight_g,
	p.product_length_cm,
	p.product_height_cm,
	p.product_width_cm,

	-- seller information

	oi.seller_id,
	s.seller_city,
	s.seller_state,

	-- Revanue and Freight information

	oi.price,
	oi.freight_value
FROM olist_order_items_dataset oi

INNER JOIN olist_orders_dataset o
    ON oi.order_id = o.order_id

LEFT JOIN olist_customers_dataset c 
    ON o.customer_id = c.customer_id 
LEFT JOIN olist_products_dataset p
    ON oi.product_id = p.product_id

LEFT JOIN product_category_name_translation T
   ON p.product_category_name = t.product_category_name

LEFT JOIN olist_sellers_dataset s
    ON oi.seller_id = s.seller_id;

SELECT * FROM vw_product_summary;

SELECT
    category_name,
	COUNT(*) AS total_items
FROM vw_product_summary
WHERE category_name = 'unknown'
GROUP BY category_name
ORDER BY total_items DESC;

--Business Kpi Analysis

SELECT 
    COUNT (*) AS delivered_orders,
	
	COUNT (DISTINCT customer_unique_id) AS unique_customers,

	ROUND((SUM( item_revenue)):: NUMERIC , 2) AS total_revanue,

	ROUND(( SUM(item_revenue)
	/
	NULLIF(COUNT(*),0)
	)::NUMERIC, 2) AS average_order_value,

	ROUND(
	   (AVG(total_freight)):: NUMERIC,2 
	)AS average_freight_per_order,

	ROUND(
	    (AVG(avg_review_score)):: NUMERIC,2
	)AS avg_review_score

FROM vw_order_summary WHERE order_status ='delivered';


select * from vw_order_summary;

