# KloudKart Database — Data Quality Diagnosis

- **Project:** KloudKart Database Repair
- **Date:** 27 November 2026
- **Prepared by:** Project author

## 1. Executive Summary

The initial database contained data-quality and integrity problems that could affect customer reporting, order processing, inventory accuracy and auditability.

The investigation identified orphaned transactional records, inconsistent order statuses, negative stock, invalid order-item prices, category hierarchy corruption and incomplete inventory audit references.

The project preserved orphaned records rather than silently deleting them, repaired the category hierarchy, implemented atomic inventory reservation, introduced direct order-to-inventory movement traceability for new orders, and built reporting solutions.

Some anomalies remain deliberately unresolved because the available data does not establish what the correct values should be.

## 2. Ranked Findings

The ranking considers potential business impact, not just the number of affected rows.

### 1. Orders referencing missing customers — High risk

**Evidence**

- 210 orders referenced customer IDs that did not exist.
- The affected orders had a recorded total value of 665,180.61.
- They contained 471 associated order-item records.
- The associated order-item line value was 663,665.84.

**How detected**

A left join between `orders.customer_id` and `customers.customer_id` identified orders without matching customer records.

**Business impact**

These orders cannot be reliably attributed to customer accounts. Customer purchase histories, customer-level spending reports and customer service investigations may therefore be incomplete.

**Action taken**

The 210 affected orders were preserved in `orphan_order_customer_archive`, with their original customer IDs and archive reasons. They were not silently deleted.

### 2. Order items referencing missing orders — High risk

**Evidence**

- 692 order-item records referenced missing orders.
- Their combined line-item value was 826,327.80.
- They represented 968 units across 631 distinct products.

**How detected**

A left join between `order_items.order_id` and `orders.order_id` identified unmatched order references.

**Business impact**

These records cannot be reliably associated with an order header. They can distort sales analysis, transaction reconciliation and historical order investigations.

**Action taken**

The 692 records were preserved in `orphan_order_item_quarantine` and removed from the active `order_items` table.

### 3. Inventory movements referencing missing products — High risk

**Evidence**

- 120 inventory movements referenced missing product IDs.
- All 120 had the reason `sale`.
- Their combined stock change was -120 units.

**How detected**

A left join between `inventory_log.product_id` and `products.product_id` identified unmatched product references.

**Business impact**

Inventory movements that cannot be associated with products weaken stock reconciliation and audit investigations.

**Action taken**

The original movement details were copied into `orphan_inventory_product_archive`. The 120 records were then removed from the active inventory log. Verification confirmed that no orphaned product references remained in the active log.

### 4. Negative product stock — High risk

**Evidence**

- 14 products had negative stock.
- The lowest recorded stock quantity was -4.

**How detected**

A query identified products where `stock_quantity < 0`.

**Business impact**

Negative stock can make available inventory unreliable and may indicate previous overselling, delayed stock updates or inaccurate adjustments.

**Action taken**

The project introduced an atomic conditional stock update in `place_order()`. This prevents the new order-placement function from selling more units than are available.

The existing negative quantities were not automatically changed because the correct stock balances must be established through investigation.

### 5. Corrupted category hierarchy — Medium to high risk

**Evidence**

The investigation identified a two-category cycle involving category IDs 9001 and 9002, and a category with ID 9003 referencing a nonexistent parent.

**How detected**

Recursive category traversal and parent-reference checks identified the cycle and missing parent.

**Business impact**

A corrupted hierarchy can cause recursive reports to omit categories, repeat categories or produce unreliable category-level inventory summaries.

**Action taken**

The hierarchy was repaired:

- Category 9002 was made a root category.
- Category 9001 was placed under category 9002.
- Category 9003 was also placed under category 9002.

Verification confirmed that all 94 categories were reachable, with a maximum depth of four.

### 6. Inconsistent order status values — Medium risk

**Evidence**

The database contained 15 textual variations of order statuses, including differences in capitalization, whitespace and spelling such as `cancelled` and `canceled`.

**How detected**

A grouped query on the original status values exposed the variations.

**Business impact**

Reports that compare status values without normalization can misclassify orders or omit valid completed transactions.

**Action taken**

The reporting logic normalizes status values using `LOWER(BTRIM(status))`. The customer spending reports include `completed`, `complete` and `shipped`, and exclude pending, cancelled and refunded orders.

The original status values were not rewritten.

### 7. Future-dated orders and inventory movements — Medium risk

**Evidence**

- 15 orders had dates later than the project date.
- 33 inventory movements were future-dated.
- The future inventory movements were sale movements matching future-dated order timestamps.

**How detected**

Date-range checks compared transaction timestamps with the project date.

**Business impact**

Future-dated transactions can distort recent-period reporting and create confusion during operational reviews.

**Action taken**

Future-dated orders are excluded from the Monday customer spending reports. The records were not deleted because their origin and intended meaning have not been established.

### 8. Invalid or missing order-item prices — Medium risk

**Evidence**

- 148 order-item records had a NULL `unit_price`.
- 152 had zero or negative unit prices.

**How detected**

Checks examined NULL and nonpositive values in `order_items.unit_price`.

**Business impact**

These records weaken line-item revenue calculations and may affect product-level sales analysis.

**Action taken**

The project uses `orders.total_amount` as the recorded customer spending value for the Monday report. It does not invent missing item prices or automatically replace nonpositive prices.

The affected records require business review before correction.

### 9. Unusually large order quantities — Medium risk; requires investigation

**Evidence**

- Six order-item records had quantities of at least 100.
- The maximum quantity was 9,999.
- The six records represented 23,994 units in total.
- Each of these lines had a calculated line value greater than its order's recorded total.

**How detected**

A query identified unusually large quantities and compared their calculated line values with their associated order totals.

**Business impact**

If these quantities are data-entry errors, they can distort product demand, inventory planning and revenue analysis.

**Action required**

Review the original transactions and confirm whether the quantities represent genuine bulk purchases, a unit-of-measure convention, test data or data-entry mistakes. They were not automatically changed.

### 10. Order-header totals and line-item totals differ — Requires investigation

**Evidence**

Comparisons between `orders.total_amount` and calculable sums of `order_items.quantity * order_items.unit_price` showed differences.

**How detected**

Order totals were compared with aggregated order-item values.

**Business impact**

Unexplained differences can affect reconciliation and financial analysis.

**Interpretation**

A difference is not automatically proof of an error. Discounts, taxes, shipping, refunds or other pricing rules may explain some differences.

**Action required**

Confirm the business rules used to calculate order totals before changing historical values.

### 11. Incomplete historical inventory movement references — High auditability concern

**Evidence**

- 281,927 active inventory-log records had no note.
- 262,088 historical sale movements had no order reference in their notes.
- The original inventory log did not contain a direct `order_id` column.

**How detected**

The investigation examined missing notes and searched historical sale movement records for order references.

**Business impact**

It is difficult to trace historical stock deductions back to the orders that caused them.

**Action taken**

The project added a nullable `order_id` column and a foreign key to `orders`. The updated `place_order()` function records the corresponding order ID for new sale movements.

Historical order references were not fabricated because the original records do not provide enough evidence to reconstruct them reliably.

### 12. Other observations — Lower or unconfirmed risk

The following findings were documented but not automatically treated as confirmed errors:

- **37 products have NULL category IDs.** Products may legitimately be uncategorized, so NULL category assignments were retained.
- **Duplicate customer emails and phone numbers exist.** Shared contact details do not prove that customer records are duplicates.
- **Repeated product names exist.** Similar names do not establish that two product records represent the same item.
- **Some orders contain repeated products.** This can be legitimate and was not automatically consolidated.
- **90 inventory movements have a zero quantity change.** These are associated with `stock_take`; they may represent a stock-check event rather than a quantity movement.

These observations should be reviewed against business rules before any destructive cleanup.

## 3. Overall Remediation Summary

| Finding | Treatment |
|---|---|
| Orders with missing customers | Preserved in archive |
| Order items with missing orders | Preserved in quarantine |
| Inventory movements with missing products | Preserved in archive; removed from active log |
| Negative stock | New order function prevents further overselling; historical balances require review |
| Category hierarchy corruption | Repaired and verified |
| Inconsistent statuses | Normalized in reporting logic |
| Future-dated transactions | Excluded from customer spending reports; retained |
| Invalid order-item prices | Flagged; not guessed or overwritten |
| Unusual quantities | Flagged for investigation |
| Header/line total differences | Flagged for business-rule review |
| Historical inventory traceability | Limitation documented; new movements linked directly |

## 4. Conclusion

The project addressed the most important integrity and operational risks without destroying questionable historical data.

The remaining anomalies require business confirmation rather than automatic database changes. This approach protects the integrity of the repaired database while making unresolved risks visible to future maintainers.