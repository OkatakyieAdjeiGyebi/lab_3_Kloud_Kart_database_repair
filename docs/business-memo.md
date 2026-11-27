# Business Memo: KloudKart Database Improvements

**To:** Nana  
**From:** Project author  
**Date:** 27 November 2026  
**Subject:** Database reliability, inventory control and reporting improvements

## Overview

The KloudKart database review identified several issues that could affect order processing, inventory accuracy and management reporting.

The project has addressed the most important technical risks while preserving questionable historical records for future investigation.

## What has improved

**1. More reliable order processing**

The new `place_order()` database function checks and deducts stock atomically. This means two customers competing for the last available unit cannot both successfully purchase it through this function.

The supplied concurrency test passed, including a test involving 400 simultaneous buyers competing for 50 units.

**2. Better inventory visibility**

The low-stock report summarizes stock across the category hierarchy, including nested categories. It also identifies products with negative stock separately.

This gives management a clearer view of inventory that may need attention.

**3. Improved customer spending reports**

The Monday reporting queries provide customer spending totals, order counts, monthly spending for the trailing 12 months, weekly spending and cumulative customer totals.

The report also identifies the top 100 customers by qualifying recorded spending.

**4. Better inventory audit records**

New orders now create inventory movements linked directly to their order IDs. This makes it easier to investigate why stock changed.

Historical movements that could not be reliably linked remain unlinked rather than being assigned invented references.

**5. Protection of historical records**

Orphaned orders, order items and inventory movements were preserved in archive or quarantine tables. This reduces the risk of losing information during database cleanup.

## Issues that still need attention

The investigation also identified 14 products with negative stock, order items with missing or nonpositive prices, unusually large quantities and differences between some order totals and their line-item values.

These records were not automatically changed because the correct values cannot be determined from the database alone.

They should be reviewed against original transaction records and business rules.

## Business benefit

The improvements provide a stronger foundation for:

- Preventing overselling during busy sales periods.
- Identifying low-stock products across nested categories.
- Reviewing customer spending and identifying high-value customers.
- Investigating inventory changes.
- Preserving historical information during future data repairs.

## Recommendation

Use the new order-placement function for application order processing, review the generated inventory and customer reports regularly, and investigate the remaining data anomalies before making historical corrections.

The work was completed within the existing PostgreSQL infrastructure, without introducing a separate database platform or additional managed infrastructure.

**What I cannot personally stand behind**

I can verify the implementation and test results in the supplied project environment, but I cannot verify production performance on KloudKart's final server, long-term backup recovery, or the correctness of unresolved historical quantities and prices. Those values require review against source transactions and the business rules used at the time.

**Overall, KloudKart now has a stronger foundation for reliable order processing, inventory control and management reporting.**