BEGIN;

-- Break the circular relationship between Promotions and Seasonal Promotions
UPDATE categories
SET parent_id = NULL
WHERE category_id = 9002;

-- Place Clearance under Promotions
UPDATE categories
SET parent_id = 9002
WHERE category_id = 9003;

COMMIT;