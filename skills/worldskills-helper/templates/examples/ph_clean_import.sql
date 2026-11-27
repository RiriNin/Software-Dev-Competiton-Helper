-- PH Additional: clean + copy the staged CSVs (stg_*) into the real tables.
-- Staging: SSMS -> right-click PHVMngtDB -> Tasks -> Import Flat File, one CSV at a time,
--          table name stg_<file>, Modify Columns: all nvarchar(MAX), Allow Nulls.
USE PHVMngtDB;

SET IDENTITY_INSERT Users ON;
INSERT INTO Users (UserID, Username, Password, Role)
SELECT TRIM(UserID), TRIM(Username), TRIM(Password), TRIM(Role) FROM stg_users_data;
SET IDENTITY_INSERT Users OFF;

SET IDENTITY_INSERT Vendors ON;
INSERT INTO Vendors (VendorID, UserID, Name, ContactPerson, Phone, Email, Specialty)
SELECT TRIM(VendorID), TRIM(UserID), TRIM(Name), TRIM(ContactPerson), TRIM(Phone), TRIM(Email), TRIM(Specialty) FROM stg_vendors_data;
SET IDENTITY_INSERT Vendors OFF;

-- TRAP: every Price has a zero-width space (NCHAR(8203)) -> remove it before converting
SET IDENTITY_INSERT Products ON;
INSERT INTO Products (ProductID, VendorID, ProductName, Price, Description)
SELECT TRIM(ProductID), TRIM(VendorID), TRIM(ProductName), CAST(REPLACE(Price, NCHAR(8203), '') AS decimal(10,2)), TRIM(Description)
FROM stg_products_data;
SET IDENTITY_INSERT Products OFF;

-- no OrderID in the CSV -> IDENTITY creates it
INSERT INTO Orders (ProductID, Quantity, OrderDate, Status)
SELECT TRIM(ProductID), TRIM(Quantity), TRIM(OrderDate), TRIM(Status) FROM stg_orders_data;

SELECT (SELECT COUNT(*) FROM Users) Users, (SELECT COUNT(*) FROM Vendors) Vendors,
       (SELECT COUNT(*) FROM Products) Products, (SELECT COUNT(*) FROM Orders) Orders, (SELECT SUM(Price) FROM Products) PriceSum;

DROP TABLE stg_users_data, stg_vendors_data, stg_products_data, stg_orders_data;
