/*
Healthcare Pharmacy Management System - SQL Server training baseline
Synthetic data only. Run in SSMS with permission to create a database.
*/
USE master;
GO
IF DB_ID(N'HealthcarePharmacy') IS NULL CREATE DATABASE HealthcarePharmacy;
GO
USE HealthcarePharmacy;
GO
IF SCHEMA_ID(N'ref') IS NULL EXEC('CREATE SCHEMA ref');
IF SCHEMA_ID(N'pharmacy') IS NULL EXEC('CREATE SCHEMA pharmacy');
IF SCHEMA_ID(N'audit') IS NULL EXEC('CREATE SCHEMA audit');
GO

/* DDL: reference and master data */
CREATE TABLE ref.Manufacturer(
 ManufacturerID int IDENTITY PRIMARY KEY, ManufacturerName nvarchar(150) NOT NULL UNIQUE,
 CountryCode char(2) NULL, IsActive bit NOT NULL DEFAULT 1);
CREATE TABLE ref.MedicationCategory(
 CategoryID int IDENTITY PRIMARY KEY, CategoryName nvarchar(100) NOT NULL UNIQUE);
CREATE TABLE ref.Medication(
 MedicationID int IDENTITY PRIMARY KEY, MedicationCode varchar(30) NOT NULL UNIQUE,
 GenericName nvarchar(160) NOT NULL, BrandName nvarchar(160) NULL, Strength nvarchar(50) NOT NULL,
 DosageForm nvarchar(50) NOT NULL, Route nvarchar(40) NOT NULL,
 CategoryID int NULL REFERENCES ref.MedicationCategory,
 ManufacturerID int NULL REFERENCES ref.Manufacturer,
 IsPrescriptionRequired bit NOT NULL DEFAULT 1, ReorderLevel decimal(12,2) NOT NULL DEFAULT 0 CHECK(ReorderLevel>=0),
 IsControlled bit NOT NULL DEFAULT 0, IsActive bit NOT NULL DEFAULT 1,
 CreatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(), ModifiedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME());
CREATE TABLE ref.PharmacyLocation(
 PharmacyLocationID int IDENTITY PRIMARY KEY, LocationCode varchar(20) NOT NULL UNIQUE,
 LocationName nvarchar(120) NOT NULL, AddressLine nvarchar(250), City nvarchar(80), IsActive bit NOT NULL DEFAULT 1);
CREATE TABLE ref.Supplier(
 SupplierID int IDENTITY PRIMARY KEY, SupplierCode varchar(20) NOT NULL UNIQUE,
 SupplierName nvarchar(160) NOT NULL, ContactEmail varchar(160), Phone varchar(30), IsActive bit NOT NULL DEFAULT 1);

CREATE TABLE pharmacy.Patient(
 PatientID bigint IDENTITY PRIMARY KEY, PatientNumber varchar(30) NOT NULL UNIQUE,
 GivenName nvarchar(80) NOT NULL, FamilyName nvarchar(80) NOT NULL, DateOfBirth date NULL,
 SexAtBirth varchar(20), Phone varchar(30), Email varchar(160), IsActive bit NOT NULL DEFAULT 1,
 CreatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(), ModifiedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME());
CREATE TABLE pharmacy.Prescriber(
 PrescriberID int IDENTITY PRIMARY KEY, PrescriberCode varchar(30) NOT NULL UNIQUE,
 GivenName nvarchar(80) NOT NULL, FamilyName nvarchar(80) NOT NULL, RegistrationNumber varchar(50),
 Specialty nvarchar(100), IsActive bit NOT NULL DEFAULT 1);

CREATE TABLE pharmacy.Prescription(
 PrescriptionID bigint IDENTITY PRIMARY KEY, PrescriptionNumber varchar(40) NOT NULL UNIQUE,
 PatientID bigint NOT NULL REFERENCES pharmacy.Patient, PrescriberID int NOT NULL REFERENCES pharmacy.Prescriber,
 PharmacyLocationID int NOT NULL REFERENCES ref.PharmacyLocation, PrescribedAt datetime2 NOT NULL,
 ValidUntil date, PrescriptionStatus varchar(20) NOT NULL DEFAULT 'Active'
 CHECK(PrescriptionStatus IN('Active','PartiallyDispensed','FullyDispensed','Cancelled','Expired')),
 ClinicalNote nvarchar(500), CreatedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 ModifiedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME());
CREATE TABLE pharmacy.PrescriptionItem(
 PrescriptionItemID bigint IDENTITY PRIMARY KEY, PrescriptionID bigint NOT NULL REFERENCES pharmacy.Prescription,
 LineNumber smallint NOT NULL, MedicationID int NOT NULL REFERENCES ref.Medication,
 DoseInstructions nvarchar(200) NOT NULL, Route nvarchar(40) NOT NULL, Frequency nvarchar(60) NOT NULL,
 DurationDays smallint CHECK(DurationDays IS NULL OR DurationDays>0),
 QuantityPrescribed decimal(12,2) NOT NULL CHECK(QuantityPrescribed>0),
 RefillsAllowed smallint NOT NULL DEFAULT 0 CHECK(RefillsAllowed>=0),
 ItemStatus varchar(20) NOT NULL DEFAULT 'Active' CHECK(ItemStatus IN('Active','Cancelled','Completed')),
 CONSTRAINT UQ_PrescriptionItem_Line UNIQUE(PrescriptionID,LineNumber));
CREATE TABLE pharmacy.Dispense(
 DispenseID bigint IDENTITY PRIMARY KEY, DispenseNumber varchar(40) NOT NULL UNIQUE,
 PrescriptionItemID bigint NOT NULL REFERENCES pharmacy.PrescriptionItem,
 PharmacyLocationID int NOT NULL REFERENCES ref.PharmacyLocation,
 DispensedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 QuantityDispensed decimal(12,2) NOT NULL CHECK(QuantityDispensed>0), DispensedBy nvarchar(100) NOT NULL,
 PatientCounselled bit NOT NULL DEFAULT 0,
 DispenseStatus varchar(20) NOT NULL DEFAULT 'Completed' CHECK(DispenseStatus IN('Completed','Reversed')),
 Notes nvarchar(300));

/* Inventory is lot-based to support expiry and FEFO dispensing. */
CREATE TABLE pharmacy.InventoryLot(
 InventoryLotID bigint IDENTITY PRIMARY KEY, MedicationID int NOT NULL REFERENCES ref.Medication,
 PharmacyLocationID int NOT NULL REFERENCES ref.PharmacyLocation, SupplierID int NULL REFERENCES ref.Supplier,
 LotNumber varchar(60) NOT NULL, ManufactureDate date NULL, ExpiryDate date NOT NULL,
 UnitCost decimal(12,2) NOT NULL CHECK(UnitCost>=0),
 QuantityReceived decimal(12,2) NOT NULL CHECK(QuantityReceived>=0),
 QuantityOnHand decimal(12,2) NOT NULL CHECK(QuantityOnHand>=0),
 LotStatus varchar(20) NOT NULL DEFAULT 'Available'
 CHECK(LotStatus IN('Available','Quarantined','Expired','Recalled','Depleted')),
 ReceivedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 CONSTRAINT UQ_InventoryLot UNIQUE(MedicationID,PharmacyLocationID,LotNumber),
 CONSTRAINT CK_Lot_Expiry CHECK(ManufactureDate IS NULL OR ExpiryDate>ManufactureDate));
CREATE TABLE pharmacy.StockTransaction(
 StockTransactionID bigint IDENTITY PRIMARY KEY, InventoryLotID bigint NOT NULL REFERENCES pharmacy.InventoryLot,
 TransactionType varchar(20) NOT NULL CHECK(TransactionType IN('RECEIPT','DISPENSE','ADJUSTMENT','RETURN','WRITE_OFF','REVERSAL')),
 QuantityChange decimal(12,2) NOT NULL, ReferenceType varchar(30), ReferenceID bigint,
 TransactionAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(), PerformedBy nvarchar(100) NOT NULL, Remarks nvarchar(300));
CREATE TABLE pharmacy.PurchaseOrder(
 PurchaseOrderID bigint IDENTITY PRIMARY KEY, PONumber varchar(30) NOT NULL UNIQUE,
 SupplierID int NOT NULL REFERENCES ref.Supplier, PharmacyLocationID int NOT NULL REFERENCES ref.PharmacyLocation,
 OrderDate date NOT NULL, ExpectedDate date,
 POStatus varchar(20) NOT NULL DEFAULT 'Draft'
 CHECK(POStatus IN('Draft','Approved','PartiallyReceived','Received','Cancelled')));
CREATE TABLE pharmacy.PurchaseOrderItem(
 POItemID bigint IDENTITY PRIMARY KEY, PurchaseOrderID bigint NOT NULL REFERENCES pharmacy.PurchaseOrder,
 MedicationID int NOT NULL REFERENCES ref.Medication,
 QuantityOrdered decimal(12,2) NOT NULL CHECK(QuantityOrdered>0),
 UnitCost decimal(12,2) NOT NULL CHECK(UnitCost>=0),
 QuantityReceived decimal(12,2) NOT NULL DEFAULT 0 CHECK(QuantityReceived>=0),
 CONSTRAINT UQ_PO_Medication UNIQUE(PurchaseOrderID,MedicationID));
CREATE TABLE audit.PharmacyAudit(
 AuditID bigint IDENTITY PRIMARY KEY, EntityName sysname NOT NULL, EntityKey nvarchar(100) NOT NULL,
 ActionName varchar(20) NOT NULL, ChangedAt datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 ChangedBy nvarchar(128) NOT NULL DEFAULT SUSER_SNAME(), Details nvarchar(1000));

CREATE INDEX IX_Prescription_Patient_Date ON pharmacy.Prescription(PatientID,PrescribedAt DESC);
CREATE INDEX IX_Dispense_Item_Date ON pharmacy.Dispense(PrescriptionItemID,DispensedAt);
CREATE INDEX IX_InventoryLot_FEFO ON pharmacy.InventoryLot(PharmacyLocationID,MedicationID,ExpiryDate)
 INCLUDE(QuantityOnHand,LotStatus);
CREATE INDEX IX_StockTransaction_Lot_Date ON pharmacy.StockTransaction(InventoryLotID,TransactionAt);
GO

/* DML: synthetic reference data */
INSERT ref.Manufacturer(ManufacturerName,CountryCode) VALUES
(N'Northstar Pharma','IN'),(N'Riverbend Laboratories','IN'),(N'Pioneer Therapeutics','US');
INSERT ref.MedicationCategory(CategoryName) VALUES
(N'Analgesic'),(N'Antibiotic'),(N'Antidiabetic'),(N'Antihypertensive'),(N'Gastrointestinal'),(N'Vitamin');
INSERT ref.PharmacyLocation(LocationCode,LocationName,City) VALUES
('PH-KOL-01',N'Central Pharmacy',N'Kolkata'),('PH-KOL-02',N'North Clinic Pharmacy',N'Kolkata');
INSERT ref.Supplier(SupplierCode,SupplierName,ContactEmail,Phone) VALUES
('SUP-001',N'Eastern Medical Distributors','orders@example.test','555-0101'),
('SUP-002',N'HealthSource Wholesale','sales@example.test','555-0102');
INSERT ref.Medication(MedicationCode,GenericName,BrandName,Strength,DosageForm,Route,CategoryID,ManufacturerID,IsPrescriptionRequired,ReorderLevel)
SELECT v.Code,v.GenericName,v.Brand,v.Strength,v.Form,v.Route,c.CategoryID,m.ManufacturerID,v.Rx,v.Reorder
FROM (VALUES
('MED001',N'Paracetamol',N'ParaCare',N'500 mg',N'Tablet',N'Oral',N'Analgesic',N'Northstar Pharma',0,100),
('MED002',N'Amoxicillin',N'AmoxiSafe',N'500 mg',N'Capsule',N'Oral',N'Antibiotic',N'Riverbend Laboratories',1,50),
('MED003',N'Metformin',N'MetaCare',N'500 mg',N'Tablet',N'Oral',N'Antidiabetic',N'Northstar Pharma',1,60),
('MED004',N'Amlodipine',N'Amlod',N'5 mg',N'Tablet',N'Oral',N'Antihypertensive',N'Pioneer Therapeutics',1,40),
('MED005',N'Omeprazole',N'OmeSafe',N'20 mg',N'Capsule',N'Oral',N'Gastrointestinal',N'Riverbend Laboratories',1,40),
('MED006',N'Vitamin D3',N'D-Sun',N'1000 IU',N'Tablet',N'Oral',N'Vitamin',N'Northstar Pharma',0,30)
) v(Code,GenericName,Brand,Strength,Form,Route,Category,Manufacturer,Rx,Reorder)
JOIN ref.MedicationCategory c ON c.CategoryName=v.Category
JOIN ref.Manufacturer m ON m.ManufacturerName=v.Manufacturer;
INSERT pharmacy.Prescriber(PrescriberCode,GivenName,FamilyName,RegistrationNumber,Specialty) VALUES
('PR-1001',N'Asha',N'Sen','REG-SYN-1001',N'General Medicine'),
('PR-1002',N'Rahul',N'Bose','REG-SYN-1002',N'Internal Medicine'),
('PR-1003',N'Mira',N'Roy','REG-SYN-1003',N'Endocrinology');
;WITH n AS (SELECT TOP(100) ROW_NUMBER() OVER(ORDER BY (SELECT NULL)) n FROM sys.all_objects a CROSS JOIN sys.all_objects b)
INSERT pharmacy.Patient(PatientNumber,GivenName,FamilyName,DateOfBirth,SexAtBirth,Phone,Email)
SELECT CONCAT('PAT-',FORMAT(n,'00000')),
 CHOOSE((n-1)%8+1,N'Aarav',N'Ananya',N'Rohan',N'Ishita',N'Kabir',N'Meera',N'Arjun',N'Tara'),
 CHOOSE((n-1)%8+1,N'Sen',N'Bose',N'Roy',N'Ghosh',N'Das',N'Paul',N'Khan',N'Dutta'),
 DATEADD(DAY,-(9000+(n*37)%18000),CONVERT(date,'2025-01-01')),
 CHOOSE((n-1)%3+1,'Female','Male','Unknown'),CONCAT('555-',FORMAT(n,'0000')),CONCAT('patient',n,'@example.test')
FROM n;
INSERT pharmacy.InventoryLot(MedicationID,PharmacyLocationID,SupplierID,LotNumber,ManufactureDate,ExpiryDate,UnitCost,QuantityReceived,QuantityOnHand)
SELECT m.MedicationID,1,1,CONCAT('LOT-',m.MedicationCode,'-A'),
 DATEADD(MONTH,-2,CONVERT(date,GETDATE())),DATEADD(MONTH,18,CONVERT(date,GETDATE())),
 1.25,500,500 FROM ref.Medication m;
INSERT pharmacy.StockTransaction(InventoryLotID,TransactionType,QuantityChange,ReferenceType,PerformedBy,Remarks)
SELECT InventoryLotID,'RECEIPT',QuantityReceived,'OPENING_BALANCE',N'System',N'Synthetic opening inventory'
FROM pharmacy.InventoryLot;
GO

/* Views */
CREATE OR ALTER VIEW pharmacy.vw_MedicationCatalog AS
SELECT m.MedicationID,m.MedicationCode,m.GenericName,m.BrandName,m.Strength,m.DosageForm,m.Route,
 c.CategoryName,man.ManufacturerName,m.IsPrescriptionRequired,m.IsControlled,m.ReorderLevel,m.IsActive
FROM ref.Medication m LEFT JOIN ref.MedicationCategory c ON c.CategoryID=m.CategoryID
LEFT JOIN ref.Manufacturer man ON man.ManufacturerID=m.ManufacturerID;
GO
CREATE OR ALTER VIEW pharmacy.vw_PrescriptionDetails AS
SELECT p.PrescriptionID,p.PrescriptionNumber,p.PrescribedAt,p.ValidUntil,p.PrescriptionStatus,
 pt.PatientNumber,CONCAT(pt.GivenName,N' ',pt.FamilyName) PatientName,
 pr.PrescriberCode,CONCAT(pr.GivenName,N' ',pr.FamilyName) PrescriberName,loc.LocationName,
 pi.PrescriptionItemID,pi.LineNumber,m.MedicationCode,m.GenericName,m.BrandName,m.Strength,m.DosageForm,
 pi.DoseInstructions,pi.Route,pi.Frequency,pi.DurationDays,pi.QuantityPrescribed,pi.RefillsAllowed,pi.ItemStatus
FROM pharmacy.Prescription p JOIN pharmacy.Patient pt ON pt.PatientID=p.PatientID
JOIN pharmacy.Prescriber pr ON pr.PrescriberID=p.PrescriberID
JOIN ref.PharmacyLocation loc ON loc.PharmacyLocationID=p.PharmacyLocationID
JOIN pharmacy.PrescriptionItem pi ON pi.PrescriptionID=p.PrescriptionID
JOIN ref.Medication m ON m.MedicationID=pi.MedicationID;
GO
CREATE OR ALTER VIEW pharmacy.vw_InventoryOnHand AS
SELECT loc.PharmacyLocationID,loc.LocationName,m.MedicationID,m.MedicationCode,m.GenericName,m.Strength,
 SUM(CASE WHEN lot.LotStatus='Available' AND lot.ExpiryDate>=CONVERT(date,GETDATE()) THEN lot.QuantityOnHand ELSE 0 END) AvailableQuantity,
 MIN(CASE WHEN lot.LotStatus='Available' AND lot.QuantityOnHand>0 THEN lot.ExpiryDate END) NearestExpiry,
 m.ReorderLevel,
 CASE WHEN SUM(CASE WHEN lot.LotStatus='Available' AND lot.ExpiryDate>=CONVERT(date,GETDATE()) THEN lot.QuantityOnHand ELSE 0 END)<=m.ReorderLevel THEN 1 ELSE 0 END IsBelowReorderLevel
FROM ref.PharmacyLocation loc CROSS JOIN ref.Medication m
LEFT JOIN pharmacy.InventoryLot lot ON lot.PharmacyLocationID=loc.PharmacyLocationID AND lot.MedicationID=m.MedicationID
GROUP BY loc.PharmacyLocationID,loc.LocationName,m.MedicationID,m.MedicationCode,m.GenericName,m.Strength,m.ReorderLevel;
GO
CREATE OR ALTER VIEW pharmacy.vw_DispensingHistory AS
SELECT d.DispenseID,d.DispenseNumber,d.DispensedAt,d.QuantityDispensed,d.DispensedBy,d.PatientCounselled,
 d.DispenseStatus,p.PrescriptionNumber,pt.PatientID,pt.PatientNumber,
 CONCAT(pt.GivenName,N' ',pt.FamilyName) PatientName,m.MedicationCode,m.GenericName,m.Strength,loc.LocationName
FROM pharmacy.Dispense d JOIN pharmacy.PrescriptionItem pi ON pi.PrescriptionItemID=d.PrescriptionItemID
JOIN pharmacy.Prescription p ON p.PrescriptionID=pi.PrescriptionID
JOIN pharmacy.Patient pt ON pt.PatientID=p.PatientID
JOIN ref.Medication m ON m.MedicationID=pi.MedicationID
JOIN ref.PharmacyLocation loc ON loc.PharmacyLocationID=d.PharmacyLocationID;
GO
CREATE OR ALTER VIEW pharmacy.vw_ExpiryAlerts AS
SELECT lot.InventoryLotID,lot.LotNumber,m.MedicationCode,m.GenericName,m.Strength,loc.LocationName,
 lot.ExpiryDate,lot.QuantityOnHand,DATEDIFF(DAY,CONVERT(date,GETDATE()),lot.ExpiryDate) DaysToExpiry
FROM pharmacy.InventoryLot lot JOIN ref.Medication m ON m.MedicationID=lot.MedicationID
JOIN ref.PharmacyLocation loc ON loc.PharmacyLocationID=lot.PharmacyLocationID
WHERE lot.QuantityOnHand>0 AND lot.LotStatus='Available'
AND lot.ExpiryDate<=DATEADD(DAY,90,CONVERT(date,GETDATE()));
GO

/* Stored procedures */
CREATE OR ALTER PROCEDURE pharmacy.usp_CreatePrescription
 @PrescriptionNumber varchar(40),@PatientID bigint,@PrescriberID int,@PharmacyLocationID int,
 @PrescribedAt datetime2,@ValidUntil date=NULL,@ClinicalNote nvarchar(500)=NULL,@PrescriptionID bigint OUTPUT
AS
BEGIN
 SET NOCOUNT ON;
 IF NOT EXISTS(SELECT 1 FROM pharmacy.Patient WHERE PatientID=@PatientID AND IsActive=1) THROW 51101,'Active patient not found.',1;
 IF NOT EXISTS(SELECT 1 FROM pharmacy.Prescriber WHERE PrescriberID=@PrescriberID AND IsActive=1) THROW 51102,'Active prescriber not found.',1;
 INSERT pharmacy.Prescription(PrescriptionNumber,PatientID,PrescriberID,PharmacyLocationID,PrescribedAt,ValidUntil,ClinicalNote)
 VALUES(@PrescriptionNumber,@PatientID,@PrescriberID,@PharmacyLocationID,@PrescribedAt,@ValidUntil,@ClinicalNote);
 SET @PrescriptionID=SCOPE_IDENTITY();
END;
GO
CREATE OR ALTER PROCEDURE pharmacy.usp_AddPrescriptionItem
 @PrescriptionID bigint,@LineNumber smallint,@MedicationID int,@DoseInstructions nvarchar(200),
 @Route nvarchar(40),@Frequency nvarchar(60),@DurationDays smallint=NULL,
 @QuantityPrescribed decimal(12,2),@RefillsAllowed smallint=0
AS
BEGIN
 SET NOCOUNT ON;
 IF NOT EXISTS(SELECT 1 FROM pharmacy.Prescription WHERE PrescriptionID=@PrescriptionID AND PrescriptionStatus='Active') THROW 51110,'Prescription is not active.',1;
 IF NOT EXISTS(SELECT 1 FROM ref.Medication WHERE MedicationID=@MedicationID AND IsActive=1) THROW 51111,'Medication is not active.',1;
 INSERT pharmacy.PrescriptionItem(PrescriptionID,LineNumber,MedicationID,DoseInstructions,Route,Frequency,DurationDays,QuantityPrescribed,RefillsAllowed)
 VALUES(@PrescriptionID,@LineNumber,@MedicationID,@DoseInstructions,@Route,@Frequency,@DurationDays,@QuantityPrescribed,@RefillsAllowed);
END;
GO
CREATE OR ALTER PROCEDURE pharmacy.usp_ReceiveInventory
 @MedicationID int,@PharmacyLocationID int,@SupplierID int,@LotNumber varchar(60),
 @ExpiryDate date,@UnitCost decimal(12,2),@Quantity decimal(12,2),@PerformedBy nvarchar(100),@InventoryLotID bigint OUTPUT
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; BEGIN TRAN;
 IF @Quantity<=0 OR @ExpiryDate<=CONVERT(date,GETDATE()) THROW 51120,'Invalid quantity or expiry date.',1;
 INSERT pharmacy.InventoryLot(MedicationID,PharmacyLocationID,SupplierID,LotNumber,ExpiryDate,UnitCost,QuantityReceived,QuantityOnHand)
 VALUES(@MedicationID,@PharmacyLocationID,@SupplierID,@LotNumber,@ExpiryDate,@UnitCost,@Quantity,@Quantity);
 SET @InventoryLotID=SCOPE_IDENTITY();
 INSERT pharmacy.StockTransaction(InventoryLotID,TransactionType,QuantityChange,ReferenceType,ReferenceID,PerformedBy)
 VALUES(@InventoryLotID,'RECEIPT',@Quantity,'MANUAL_RECEIPT',@InventoryLotID,@PerformedBy);
 COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE pharmacy.usp_DispensePrescriptionItem
 @PrescriptionItemID bigint,@PharmacyLocationID int,@Quantity decimal(12,2),
 @DispensedBy nvarchar(100),@PatientCounselled bit=0,@DispenseNumber varchar(40),@DispenseID bigint OUTPUT
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 DECLARE @RxID bigint,@MedID int,@RxLoc int,@Remaining decimal(12,2);
 BEGIN TRAN;
 SELECT @RxID=p.PrescriptionID,@MedID=pi.MedicationID,@RxLoc=p.PharmacyLocationID
 FROM pharmacy.PrescriptionItem pi WITH(UPDLOCK,HOLDLOCK)
 JOIN pharmacy.Prescription p ON p.PrescriptionID=pi.PrescriptionID
 WHERE pi.PrescriptionItemID=@PrescriptionItemID AND pi.ItemStatus='Active'
 AND p.PrescriptionStatus IN('Active','PartiallyDispensed') AND (p.ValidUntil IS NULL OR p.ValidUntil>=CONVERT(date,GETDATE()));
 IF @RxID IS NULL THROW 51130,'Active valid prescription item not found.',1;
 IF @RxLoc<>@PharmacyLocationID THROW 51131,'Wrong dispensing location.',1;
 IF @Quantity<=0 THROW 51132,'Quantity must be positive.',1;
 SELECT @Remaining=pi.QuantityPrescribed-ISNULL(SUM(CASE WHEN d.DispenseStatus='Completed' THEN d.QuantityDispensed ELSE 0 END),0)
 FROM pharmacy.PrescriptionItem pi LEFT JOIN pharmacy.Dispense d ON d.PrescriptionItemID=pi.PrescriptionItemID
 WHERE pi.PrescriptionItemID=@PrescriptionItemID GROUP BY pi.QuantityPrescribed;
 IF @Quantity>@Remaining THROW 51133,'Quantity exceeds remaining prescribed quantity.',1;

 DECLARE @Need decimal(12,2)=@Quantity,@LotID bigint,@OnHand decimal(12,2),@Use decimal(12,2);
 DECLARE lots CURSOR LOCAL FAST_FORWARD FOR
 SELECT InventoryLotID,QuantityOnHand FROM pharmacy.InventoryLot WITH(UPDLOCK,ROWLOCK)
 WHERE MedicationID=@MedID AND PharmacyLocationID=@PharmacyLocationID AND LotStatus='Available'
 AND ExpiryDate>=CONVERT(date,GETDATE()) AND QuantityOnHand>0 ORDER BY ExpiryDate,InventoryLotID;
 OPEN lots; FETCH NEXT FROM lots INTO @LotID,@OnHand;
 WHILE @@FETCH_STATUS=0 AND @Need>0
 BEGIN
  SET @Use=CASE WHEN @OnHand>=@Need THEN @Need ELSE @OnHand END;
  UPDATE pharmacy.InventoryLot SET QuantityOnHand=QuantityOnHand-@Use,
   LotStatus=CASE WHEN QuantityOnHand-@Use=0 THEN 'Depleted' ELSE LotStatus END WHERE InventoryLotID=@LotID;
  INSERT pharmacy.StockTransaction(InventoryLotID,TransactionType,QuantityChange,ReferenceType,ReferenceID,PerformedBy,Remarks)
  VALUES(@LotID,'DISPENSE',-@Use,'PRESCRIPTION_ITEM',@PrescriptionItemID,@DispensedBy,N'FEFO allocation');
  SET @Need-=@Use; FETCH NEXT FROM lots INTO @LotID,@OnHand;
 END;
 CLOSE lots; DEALLOCATE lots;
 IF @Need>0 THROW 51134,'Insufficient eligible stock.',1;
 INSERT pharmacy.Dispense(DispenseNumber,PrescriptionItemID,PharmacyLocationID,QuantityDispensed,DispensedBy,PatientCounselled)
 VALUES(@DispenseNumber,@PrescriptionItemID,@PharmacyLocationID,@Quantity,@DispensedBy,@PatientCounselled);
 SET @DispenseID=SCOPE_IDENTITY();
 UPDATE pharmacy.Prescription SET PrescriptionStatus=
 CASE WHEN NOT EXISTS(
  SELECT 1 FROM pharmacy.PrescriptionItem pi
  OUTER APPLY(SELECT SUM(d.QuantityDispensed) q FROM pharmacy.Dispense d
   WHERE d.PrescriptionItemID=pi.PrescriptionItemID AND d.DispenseStatus='Completed') x
  WHERE pi.PrescriptionID=@RxID AND pi.ItemStatus='Active' AND ISNULL(x.q,0)<pi.QuantityPrescribed)
 THEN 'FullyDispensed' ELSE 'PartiallyDispensed' END,ModifiedAt=SYSUTCDATETIME()
 WHERE PrescriptionID=@RxID;
 INSERT audit.PharmacyAudit(EntityName,EntityKey,ActionName,Details)
 VALUES('Dispense',CONVERT(nvarchar(100),@DispenseID),'INSERT',CONCAT('Item=',@PrescriptionItemID,'; Qty=',@Quantity));
 COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE pharmacy.usp_AdjustInventory
 @InventoryLotID bigint,@QuantityChange decimal(12,2),@Reason nvarchar(300),@PerformedBy nvarchar(100)
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON; BEGIN TRAN;
 UPDATE pharmacy.InventoryLot WITH(UPDLOCK) SET QuantityOnHand=QuantityOnHand+@QuantityChange,
 LotStatus=CASE WHEN QuantityOnHand+@QuantityChange=0 THEN 'Depleted' ELSE LotStatus END
 WHERE InventoryLotID=@InventoryLotID AND QuantityOnHand+@QuantityChange>=0 AND LotStatus IN('Available','Depleted');
 IF @@ROWCOUNT=0 THROW 51140,'Lot missing or adjustment would make stock negative.',1;
 INSERT pharmacy.StockTransaction(InventoryLotID,TransactionType,QuantityChange,ReferenceType,PerformedBy,Remarks)
 VALUES(@InventoryLotID,'ADJUSTMENT',@QuantityChange,'MANUAL',@PerformedBy,@Reason);
 COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE pharmacy.usp_GetLowStock @PharmacyLocationID int=NULL
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM pharmacy.vw_InventoryOnHand
 WHERE IsBelowReorderLevel=1 AND (@PharmacyLocationID IS NULL OR PharmacyLocationID=@PharmacyLocationID)
 ORDER BY LocationName,GenericName;
END;
GO
CREATE OR ALTER PROCEDURE pharmacy.usp_GetPatientMedicationHistory
 @PatientID bigint,@FromDate date=NULL,@ToDate date=NULL
AS
BEGIN
 SET NOCOUNT ON;
 SELECT * FROM pharmacy.vw_DispensingHistory
 WHERE PatientID=@PatientID AND DispensedAt>=ISNULL(@FromDate,'19000101')
 AND DispensedAt<DATEADD(DAY,1,ISNULL(@ToDate,'99991231')) ORDER BY DispensedAt DESC;
END;
GO

/* Example: create a prescription and its first line. */
DECLARE @Rx bigint;
EXEC pharmacy.usp_CreatePrescription
 @PrescriptionNumber='RX-DEMO-0001',@PatientID=1,@PrescriberID=1,@PharmacyLocationID=1,
 @PrescribedAt=SYSUTCDATETIME(),@ValidUntil=DATEADD(DAY,30,CONVERT(date,GETDATE())),
 @ClinicalNote=N'Synthetic training example',@PrescriptionID=@Rx OUTPUT;
EXEC pharmacy.usp_AddPrescriptionItem @PrescriptionID=@Rx,@LineNumber=1,@MedicationID=1,
 @DoseInstructions=N'As directed by prescriber',@Route=N'Oral',@Frequency=N'Twice daily',
 @DurationDays=5,@QuantityPrescribed=10,@RefillsAllowed=0;
GO

/* Validation / reporting queries */
-- SELECT * FROM pharmacy.vw_MedicationCatalog;
-- SELECT * FROM pharmacy.vw_PrescriptionDetails;
-- SELECT * FROM pharmacy.vw_InventoryOnHand;
-- SELECT * FROM pharmacy.vw_ExpiryAlerts ORDER BY ExpiryDate;
-- EXEC pharmacy.usp_GetLowStock;
-- EXEC pharmacy.usp_GetPatientMedicationHistory @PatientID=1;
-- SELECT * FROM pharmacy.StockTransaction ORDER BY TransactionAt DESC;
