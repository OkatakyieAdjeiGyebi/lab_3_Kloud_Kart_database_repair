## Improvement Beyond the Original Requirements: Direct Inventory-to-Order Traceability

### What was implemented

Beyond the original assignment requirements, I improved the inventory audit system by introducing direct traceability between inventory movements and the orders responsible for them.

Originally, the `inventory_log` table recorded product stock changes but did not contain a dedicated reference to the corresponding order. This made it difficult to investigate which transaction caused a particular sale-related stock reduction.

I added a nullable `order_id` column to `inventory_log`, established a foreign key relationship with the `orders` table, and updated the `place_order()` function to record the corresponding order ID whenever a new sale movement is created. Supporting indexes were also added to improve lookups.

Historical movements were left without order references where the original relationship could not be reliably established.

### Testing

The improvement was tested using a transaction that placed an order and verified that exactly one matching inventory movement was created with the correct order ID, product ID, quantity change and reason. The test transaction was rolled back afterward.

### Business value to Nana and Adwoa

This improvement makes inventory investigations more straightforward. When stock changes, Adwoa can trace new sale-related movements back to the corresponding order rather than manually searching through transaction records.

It improves accountability, supports stock discrepancy investigations and provides a stronger foundation for resolving customer complaints.

### Why this qualifies as an additional improvement

The original requirement called for an inventory movement audit trail. This implementation goes further by connecting each new sale movement directly to its originating order, making the audit trail more useful for day-to-day business operations.