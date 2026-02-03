# 🏦 Banking Database System

A SQL Server–based banking database for managing clients, accounts, transactions, balances, and audit logs.

---

## 📌 Overview

This project implements a **relational banking system** using **Microsoft SQL Server (T-SQL)**.  
It supports customer management, account creation, secure money transfers, automatic balance tracking, and full audit logging.

---

## 🗂️ Database Schema

### Core Tables

| Table | Description |
|------|------------|
| `cities` | City information |
| `client` | Customer personal data |
| `account` | Bank account details and IBAN |
| `account_cache` | Cached account balance |
| `account_detail` | Transaction history |
| `log` | Audit log for data changes |

All relationships are enforced using **foreign keys**.

---

## ⭐ Key Features

- Automated **Lithuanian IBAN (LT)** generation  
- Multiple accounts per client  
- Secure money transfers with balance validation  
- Real-time balance caching via triggers  
- Full transaction history  
- Automatic audit logging (INSERT / UPDATE)  
- Optimized performance using indexes  
- Transaction-safe operations with rollback support  



Customer information with city details.
```sql
SELECT * FROM Customer_data;
