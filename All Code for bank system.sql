CREATE TABLE cities (
    id INT PRIMARY KEY IDENTITY(1,1),
    city_name NVARCHAR(100) NOT NULL
);

CREATE TABLE client (
    ID INT PRIMARY KEY IDENTITY(1,1),
    name NVARCHAR(100) NOT NULL,
    surname NVARCHAR(100) NOT NULL,
    phone NVARCHAR(20),
    city_id INT NOT NULL,
    address NVARCHAR(255),
    FOREIGN KEY (city_id) REFERENCES cities(id)
);

CREATE TABLE account (
    ID INT PRIMARY KEY IDENTITY(1,1),
    client_id INT NOT NULL,
    account_name NVARCHAR(100),
    creating_date DATE DEFAULT GETDATE(),
    IBAN NVARCHAR(34) UNIQUE,
    FOREIGN KEY (client_id) REFERENCES client(ID)
);

CREATE TABLE account_cache (
    ID INT PRIMARY KEY IDENTITY(1,1),
    account_ID INT NOT NULL,
    balance DECIMAL(18, 2),
    FOREIGN KEY (account_ID) REFERENCES account(ID) ON DELETE CASCADE
);


CREATE TABLE account_detail (
    ID INT PRIMARY KEY IDENTITY(1,1),
    account_id INT NOT NULL,
    creating_date DATETIME,
    value decimal(18,2) NOT NULL, 
    FOREIGN KEY (account_id) REFERENCES account(ID)
);

CREATE TABLE log (
    ID INT PRIMARY KEY IDENTITY(1,1),
    table_name NVARCHAR(100),
    field NVARCHAR(100),
    old_value NVARCHAR(MAX),
    timestamp DATETIME DEFAULT GETDATE(),
    record_id INT
);


-- Improves performance when searching clients by city
CREATE INDEX IX_client_city_id ON client(city_id);

-- Speeds up queries that retrieve all accounts belonging to a specific client
CREATE INDEX IX_account_client_id ON account(client_id);

-- Optimizes balance lookups for a specific account
CREATE INDEX IX_account_cache_account_id ON account_cache(account_ID);

-- Improves performance when retrieving transaction history for an account
CREATE INDEX IX_account_detail_account_id ON account_detail(account_id);

-- Speeds up searching clients by surname and name
CREATE INDEX IX_client_name_surname ON client(surname, name);

-- Optimizes queries that search accounts by client and sort them by creation date
CREATE INDEX IX_account_client_date ON account(client_id, creating_date DESC);

-- Improves performance when retrieving account transactions ordered by date
CREATE INDEX IX_account_detail_account_date ON account_detail(account_id, creating_date DESC);


-- This view displays basic customer information along with their city details.
-- Used to easily retrieve client personal data without querying multiple tables

CREATE VIEW Customer_data AS
SELECT
    c.name,
    c.surname,
    city.city_name,
    c.address,
    c.phone
FROM dbo.client c
JOIN dbo.cities city ON c.city_id = city.id;


-- This view shows clients together with their bank account information.
-- Includes account name, IBAN, and current balance for each account.
CREATE VIEW Client_accounts AS
SELECT 
      c.ID,
      c.name,
      c.surname,
      a.account_name,
      a.IBAN,
      ac.balance
FROM dbo.client c
JOIN dbo.account a ON c.ID = a.client_id
JOIN dbo.account_cache ac ON a.ID = ac.account_ID;



-- This function generates a Lithuanian IBAN based on account number
CREATE FUNCTION dbo.GenerateIBAN (@accountNumber INT)
RETURNS NVARCHAR(34)
AS
BEGIN
    DECLARE @bankCode NVARCHAR(5) = '70440'; -- Bank code for the IBAN
    DECLARE @accountNumberStr NVARCHAR(11);
    DECLARE @bban NVARCHAR(16);
    DECLARE @ibanWithoutCheck NVARCHAR(50);
    DECLARE @checkDigit INT;
    DECLARE @remainder INT = 0;
    DECLARE @i INT;
    DECLARE @iban NVARCHAR(34);

    SET @accountNumberStr = CAST(10000000000 + @accountNumber AS NVARCHAR(11));

    -- Combine bank code and account number to form BBAN
    SET @bban = @bankCode + @accountNumberStr;

    -- Numeric string for MOD 97: BBAN + LT00 = '213000'
    -- '213000' corresponds to letters 'LT' converted to numbers (L=21, T=30) + '00' for check digits
    SET @ibanWithoutCheck = @bban + '213000';

    -- Calculate MOD 97 digit by digit
    SET @i = 1;
    WHILE @i <= LEN(@ibanWithoutCheck)
    BEGIN
        SET @remainder = (@remainder * 10 + CAST(SUBSTRING(@ibanWithoutCheck, @i, 1) AS INT)) % 97;
        SET @i = @i + 1;
    END

    SET @checkDigit = 98 - @remainder;

    -- Format final IBAN 
    SET @iban = 'LT' + RIGHT('0' + CAST(@checkDigit AS NVARCHAR), 2) 
                + @bankCode + @accountNumberStr;

    RETURN @iban;
END
GO


-- This procedure adds a new customer and creates an account
-- Handles both new and existing customers
CREATE PROCEDURE dbo.AddCustomerWithAccount
    @name NVARCHAR(100),
    @surname NVARCHAR(100),
    @phone NVARCHAR(20) = NULL,
    @city_id INT,
    @address NVARCHAR(255) = NULL,
    @account_name NVARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    -- Variables to store client and account IDs, IBAN, account count, and default account name
    DECLARE @client_id INT;
    DECLARE @newAccountID INT;
    DECLARE @iban NVARCHAR(34);
    DECLARE @accountCount INT;
    DECLARE @defaultAccountName NVARCHAR(100);
    
    BEGIN TRANSACTION;
    BEGIN TRY
        -- check if customer already exists using name, surname, and phone
        SELECT @client_id = ID
        FROM client
        WHERE name = @name  
            AND surname = @surname 
            AND (phone = @phone OR (phone IS NULL AND @phone IS NULL));
        
        -- If customer doesn't exist, create new customer
        IF @client_id IS NULL
        BEGIN
            INSERT INTO client (name, surname, phone, city_id, address)
            VALUES (@name, @surname, @phone, @city_id, @address);

            -- Get the newly created client ID
            SET @client_id = SCOPE_IDENTITY();
            
            -- Set default account name for first account
            SET @defaultAccountName = COALESCE(@account_name, 'Main Account');
            
        END
        ELSE
        BEGIN
            -- Customer exists, counting his/her accounts
            SELECT @accountCount = COUNT(*)
            FROM account
            WHERE client_id = @client_id;
            
            -- Set default account name for additional accounts
            SET @defaultAccountName = COALESCE(@account_name, 
                'Account ' + CAST(@accountCount + 1 AS NVARCHAR));
            
        END
        
        -- Create new account for the customer
        INSERT INTO account (client_id, account_name, creating_date, IBAN)
        VALUES (@client_id, @defaultAccountName, GETDATE(), NULL);
        
        SET @newAccountID = SCOPE_IDENTITY();
        
        -- Generate IBAN based on account ID
        SET @iban = dbo.GenerateIBAN(@newAccountID);
        
        -- Update account with generated IBAN
        UPDATE account
        SET IBAN = @iban
        WHERE ID = @newAccountID;
        
        -- Create initial cache entry with zero balance
        INSERT INTO account_cache (account_ID, balance)
        VALUES (@newAccountID, 0.00);
        
        COMMIT TRANSACTION;
        
        -- Return the created account details with customer info
        SELECT 
            c.ID AS client_id,
            c.name,
            c.surname,
            c.phone,
            ci.city_name,
            a.ID AS account_id,
            a.account_name,
            a.IBAN,
            a.creating_date,
            ac.balance
        FROM account a
        INNER JOIN client c ON a.client_id = c.ID
        INNER JOIN cities ci ON c.city_id = ci.id
        LEFT JOIN account_cache ac ON a.ID = ac.account_ID
        WHERE a.ID = @newAccountID;
        
    END TRY
    BEGIN CATCH
        -- Rollback transaction if an error occurs
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;
        
        -- Raise the error to the caller
        DECLARE @ErrorMessage NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrorSeverity INT = ERROR_SEVERITY();
        DECLARE @ErrorState INT = ERROR_STATE();
        
        RAISERROR(@ErrorMessage, @ErrorSeverity, @ErrorState);
    END CATCH
END;
GO



-- c. Procedure for transferring money between accounts
CREATE PROCEDURE TransferMoney
    @Sender_IBAN   NVARCHAR(34),
    @Receiver_IBAN NVARCHAR(34),
    @Amount        DECIMAL(18, 2)
AS
BEGIN
    SET NOCOUNT ON;
    
    DECLARE @FromAccountID INT;
    DECLARE @ToAccountID INT;
    DECLARE @CurrentBalance DECIMAL(18, 2);
    DECLARE @ErrorMsg NVARCHAR(500);
    
    BEGIN TRANSACTION;
    
    BEGIN TRY
        -- Validate amount
        IF @Amount <= 0
        BEGIN
            RAISERROR('Transfer amount must be greater than zero.', 16, 1);
            ROLLBACK TRANSACTION;
            RETURN;
        END
        
        -- Get sender's account ID
        SELECT @FromAccountID = ID
        FROM account
        WHERE IBAN = @Sender_IBAN;
        
        IF @FromAccountID IS NULL
        BEGIN
            RAISERROR('Sender account (SENDER IBAN) not found.', 16, 1);
            ROLLBACK TRANSACTION;
            RETURN;
        END
        
        -- Get recipient's account ID
        SELECT @ToAccountID = ID
        FROM account
        WHERE IBAN = @Receiver_IBAN;
        
        IF @ToAccountID IS NULL
        BEGIN
            RAISERROR('Recipient account (RECEIVER IBAN) not found.', 16, 1);
            ROLLBACK TRANSACTION;
            RETURN;
        END
        
        -- Check if accounts are the same
        IF @FromAccountID = @ToAccountID
        BEGIN
            RAISERROR('Cannot transfer to the same account.', 16, 1);
            ROLLBACK TRANSACTION;
            RETURN;
        END
        
        -- Check current balance from account_cache
        SELECT @CurrentBalance = balance
        FROM account_cache
        WHERE account_ID = @FromAccountID;
        
        -- If no cache record exists, calculate from account_detail
        IF @CurrentBalance IS NULL
        BEGIN
            SELECT @CurrentBalance = ISNULL(SUM(value), 0)
            FROM account_detail
            WHERE account_id = @FromAccountID;
        END
        
        -- Check if sufficient funds
        IF @CurrentBalance < @Amount
        BEGIN
            SET @ErrorMsg = 'Insufficient funds in sender account. Current balance: ' + 
                            CAST(@CurrentBalance AS NVARCHAR(50)) + 
                            ', Required: ' + 
                            CAST(@Amount AS NVARCHAR(50));
            RAISERROR(@ErrorMsg, 16, 1);
            ROLLBACK TRANSACTION;
            RETURN;
        END
        
        -- Debit sender
        INSERT INTO account_detail (account_id, creating_date, value)
        VALUES (@FromAccountID, GETDATE(), -@Amount);
        
        -- Credit receiver
        INSERT INTO account_detail (account_id, creating_date, value)
        VALUES (@ToAccountID, GETDATE(), @Amount);
        
        COMMIT TRANSACTION;
        
        PRINT 'Transfer completed successfully.';
        PRINT 'Amount: ' + CAST(@Amount AS NVARCHAR(50));
        PRINT 'Sender IBAN: ' + @Sender_IBAN;
        PRINT 'Receiver IBAN: ' + @Receiver_IBAN;
        
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;
        
        DECLARE @ErrorMessage NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrorSeverity INT = ERROR_SEVERITY();
        DECLARE @ErrorState INT = ERROR_STATE();
        
        RAISERROR(@ErrorMessage, @ErrorSeverity, @ErrorState);
    END CATCH
END;
GO

-- Trigger automatically updates the account_cache table whenever
-- transactions are inserted or updated in account_detail.
CREATE TRIGGER trg_UpdateAccountCache
ON account_detail
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Update the account_cache table for all affected accounts
    MERGE account_cache AS target
    USING (
        -- Select accounts affected by the insert/update and calculate new balance
        SELECT account_id, SUM(value) AS new_balance
        FROM account_detail
        WHERE account_id IN (SELECT DISTINCT account_id FROM inserted)
        GROUP BY account_id
    ) AS source (account_id, new_balance)
    ON target.account_ID = source.account_id
    WHEN MATCHED THEN
    -- If account exists in cache, update the balance
        UPDATE SET balance = source.new_balance
    WHEN NOT MATCHED BY TARGET THEN
        INSERT (account_ID, balance)
        VALUES (source.account_id, source.new_balance);
END;
GO

-- This trigger logs all changes in every table and stores them in the log table

CREATE TRIGGER trg_Log_Cities
ON cities
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    
    -- Log INSERT operations
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'cities' AS table_name,
        'city_name' AS field,
        'NEW' AS old_value,
        GETDATE() AS timestamp,
        i.id AS record_id
    FROM inserted i
    WHERE NOT EXISTS (SELECT 1 FROM deleted d WHERE d.id = i.id);
    
    -- Log UPDATE operations
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'cities' AS table_name,
        'city_name' AS field,
        d.city_name AS old_value,
        GETDATE() AS timestamp,
        i.id AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.id = d.id
    WHERE i.city_name != d.city_name;
END;
GO

CREATE TRIGGER trg_Log_Client
ON client
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    
    -- Log INSERT operations (new records)
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'client' AS table_name,
        'all_fields' AS field,
        'NEW' AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    WHERE NOT EXISTS (SELECT 1 FROM deleted d WHERE d.ID = i.ID);
    
    -- Log UPDATE operations for name
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'client' AS table_name,
        'name' AS field,
        d.name AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.ID = d.ID
    WHERE i.name != d.name;
    
    -- Log UPDATE operations for surname
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'client' AS table_name,
        'surname' AS field,
        d.surname AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.ID = d.ID
    WHERE i.surname != d.surname;
    
    -- Log UPDATE operations for phone
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'client' AS table_name,
        'phone' AS field,
        d.phone AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.ID = d.ID
    WHERE ISNULL(i.phone, '') != ISNULL(d.phone, '');
    
    -- Log UPDATE operations for city_id
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'client' AS table_name,
        'city_id' AS field,
        CAST(d.city_id AS NVARCHAR(MAX)) AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.ID = d.ID
    WHERE i.city_id != d.city_id;
    
    -- Log UPDATE operations for address
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'client' AS table_name,
        'address' AS field,
        d.address AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.ID = d.ID
    WHERE ISNULL(i.address, '') != ISNULL(d.address, '');
END;
GO


CREATE TRIGGER trg_Log_Account
ON account
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    
    -- Log INSERT operations (new records)
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'account' AS table_name,
        'all_fields' AS field,
        'NEW' AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    WHERE NOT EXISTS (SELECT 1 FROM deleted d WHERE d.ID = i.ID);
    
    -- Log UPDATE operations for account_name
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'account' AS table_name,
        'account_name' AS field,
        d.account_name AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.ID = d.ID
    WHERE ISNULL(i.account_name, '') != ISNULL(d.account_name, '');
    
    -- Log UPDATE operations for IBAN
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'account' AS table_name,
        'IBAN' AS field,
        d.IBAN AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.ID = d.ID
    WHERE ISNULL(i.IBAN, '') != ISNULL(d.IBAN, '');
END;
GO

CREATE TRIGGER trg_Log_AccountCache
ON account_cache
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    
    -- Log INSERT operations (new records)
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'account_cache' AS table_name,
        'all_fields' AS field,
        'NEW' AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    WHERE NOT EXISTS (SELECT 1 FROM deleted d WHERE d.ID = i.ID);
    
    -- Log UPDATE operations for balance
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'account_cache' AS table_name,
        'balance' AS field,
        CAST(d.balance AS NVARCHAR(MAX)) AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.ID = d.ID
    WHERE ISNULL(i.balance, 0) != ISNULL(d.balance, 0);
END;
GO

CREATE TRIGGER trg_Log_AccountDetail
ON account_detail
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    
    -- Log INSERT operations (new records)
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'account_detail' AS table_name,
        'all_fields' AS field,
        'NEW' AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    WHERE NOT EXISTS (SELECT 1 FROM deleted d WHERE d.ID = i.ID);
    
    -- Log UPDATE operations for value
    INSERT INTO log (table_name, field, old_value, timestamp, record_id)
    SELECT 
        'account_detail' AS table_name,
        'value' AS field,
        CAST(d.value AS NVARCHAR(MAX)) AS old_value,
        GETDATE() AS timestamp,
        i.ID AS record_id
    FROM inserted i
    INNER JOIN deleted d ON i.ID = d.ID
    WHERE i.value != d.value;
END;
GO


-- This function used to get customers and their total balance by city ID
CREATE FUNCTION dbo.Get_by_cities (@city_id INT)
RETURNS TABLE
AS
RETURN
(
    SELECT 
        c.name,
        c.surname,
        ISNULL(SUM(ac.balance), 0) AS total_balance
    FROM client c
    LEFT JOIN account a ON c.ID = a.client_id
    LEFT JOIN account_cache ac ON a.ID = ac.account_ID
    WHERE c.city_id = @city_id
    GROUP BY c.ID, c.name, c.surname
);
GO


