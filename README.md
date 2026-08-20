# Enterprise Banking & Transaction Database System (MS SQL Server)

An enterprise-grade relational database architecture engineered with T-SQL for high-throughput core banking operations. The system features ACID-compliant transaction processing, automated ISO 13616-compliant IBAN generation, an automated real-time cache layer, and a granular multi-table audit logging engine.

---

## Technical Highlights & Architecture Features

* **ACID-Compliant Money Transfers:** Explicit transaction management (`BEGIN TRANSACTION`, `ROLLBACK`, `TRY...CATCH`) ensuring zero partial updates or race conditions during multi-account operations.
* **Algorithmic IBAN Generation:** A custom T-SQL scalar function implementing the standard **ISO 13616 / MOD 97** check-digit algorithm to generate valid Lithuanian IBANs dynamically upon account creation.
* **Real-time Balance Caching (`MERGE` Trigger):** Eliminates costly `SUM()` aggregation scans on raw ledger tables (`account_detail`) by utilizing an atomic set-based `MERGE` trigger that keeps `account_cache` in sync.
* **Audit Trail & Logging Engine:** Dedicated triggers capturing `INSERT` and `UPDATE` operations across core entities, tracking field-level historical values (`old_value`), system timestamps, and record IDs.
* **Query Performance Tuning:** Strategic composite and single-column non-clustered indexes created for foreign keys, search predicates, and sorting columns (`creating_date DESC`).

---

## Entity Relationship & Schema Design

The database uses a ledger-style architecture where atomic transactions drive the user balances.

| Table Name | Description | Key Features |
| :--- | :--- | :--- |
| **`cities`** | Master directory of cities | Primary Key, Foreign Key reference for clients |
| **`client`** | Customer personal & contact data | FK to `cities`, Composite indexed for name lookups |
| **`account`** | Customer bank accounts | Unique IBAN, FK to `client`, indexed by creation date |
| **`account_cache`** | Cached account balances | Cascade delete FK to `account`, updated via `MERGE` |
| **`account_detail`** | Transaction ledger (Debits/Credits) | Ledger entries storing positive/negative values |
| **`log`** | System-wide audit log | Stores old values, timestamps, and target tables |

---

## Core Components & Logic

### 1. Algorithmic IBAN Generator (`dbo.GenerateIBAN`)
Calculates a valid Lithuanian IBAN using national bank code `70440` and account sequence numbers via string manipulation and digit-by-digit MOD 97 check-digit arithmetic.

### 2. Transactional Money Transfer (`dbo.TransferMoney`)
A stored procedure designed for financial safety:
* Validates positive transfer amounts and verifies account existence.
* Checks sufficient funds via `account_cache` (falling back to `account_detail` ledger if uncached).
* Performs dual ledger insertions (negative value for sender, positive value for recipient) inside a protected transaction block with complete rollback on failure.

### 3. Automatic Customer Onboarding (`dbo.AddCustomerWithAccount`)
An idempotent procedure that identifies existing clients by unique attributes or creates a new client record, automatically generates a default account name, formats a new IBAN, and initializes a zero balance in the cache layer.

### 4. Cache Engine (`trg_UpdateAccountCache`)
Instead of recalculating balances on every read, this `AFTER INSERT, UPDATE` trigger executes a set-based `MERGE` query against `account_cache` based on the delta present in the `inserted` table.

---

## Indexing Strategy

Targeted non-clustered indexes are deployed to eliminate table scans on high-cardinality queries:

* **Foreign Key Optimization:** `IX_client_city_id`, `IX_account_client_id`, `IX_account_detail_account_id`
* **Name Lookups:** `IX_client_name_surname` (Composite index on `surname, name`)
* **Time-Series Queries:** `IX_account_client_date` and `IX_account_detail_account_date` with `DESC` ordering for quick retrieval of recent transaction history.

---

## Views & Inline Functions

* **`dbo.Customer_data`:** Joins client details with city names for reporting without exposing underlying keys.
* **`dbo.Client_accounts`:** Provides a quick overview of active balances by joining client, account, and cache tables.
* **`dbo.Get_by_cities(@city_id)`:** Inline table-valued function (iTVF) returning client details and aggregate balance totals filtered by city ID.

---

## Setup & Deployment

1. Open **SQL Server Management Studio (SSMS)** or Azure Data Studio.
2. Connect to your MS SQL Server instance.
3. Open a new query window and execute `schema.sql` (or run the provided setup script).
4. Verify table and procedure creation by running:

```sql
-- Test Customer Onboarding
EXEC dbo.AddCustomerWithAccount 
    @name = 'Jonas', 
    @surname = 'Jonaitis', 
    @phone = '+37060000000', 
    @city_id = 1, 
    @address = 'Gedimino pr. 1', 
    @account_name = 'Main Account';
