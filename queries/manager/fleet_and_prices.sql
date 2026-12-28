-- NOVARO Car Rental | Cars, prices and branches
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Add a car
-- ============================================================
SET NOCOUNT ON;
-- Manager adds one physical car to the fleet (BRD S20). The car copies its specs, daily price
-- and photo from the chosen model and colour, so the fleet and booking screens pick it up at once.
DECLARE @mid uniqueidentifier = TRY_CAST(@ModelId AS uniqueidentifier);
DECLARE @cid uniqueidentifier = TRY_CAST(@ColorId AS uniqueidentifier);
DECLARE @bid uniqueidentifier = TRY_CAST(@BranchId AS uniqueidentifier);
DECLARE @plate nvarchar(20) = UPPER(LTRIM(RTRIM(ISNULL(@PlateNumber, N''))));
DECLARE @km int = TRY_CAST(NULLIF(LTRIM(RTRIM(ISNULL(@Mileage, N''))), N'') AS int);
DECLARE @msg nvarchar(200) = NULL;
DECLARE @ok bit = 0;

IF NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
  SET @msg = N'Only managers can add cars to the fleet.';
ELSE IF @mid IS NULL OR NOT EXISTS (SELECT 1 FROM rntldf.VehicleModels WHERE Id = @mid)
  SET @msg = N'Please choose a car model.';
ELSE IF @cid IS NULL OR NOT EXISTS (SELECT 1 FROM rntldf.VehicleModelColors WHERE Id = @cid AND VehicleModelId = @mid)
  SET @msg = N'Please choose a colour of this model.';
ELSE IF @bid IS NULL OR NOT EXISTS (SELECT 1 FROM rntldf.Branches WHERE Id = @bid AND IsActive = 1)
  SET @msg = N'Please choose an open branch.';
ELSE IF LEN(@plate) < 5
  SET @msg = N'Please enter the plate number (for example 34 NVR 212).';
ELSE IF EXISTS (SELECT 1 FROM rntldf.Vehicles WHERE IsActive = 1 AND UPPER(LTRIM(RTRIM(PlateNumber))) = @plate)
  SET @msg = CONCAT(N'A car with plate ', @plate, N' is already in the fleet.');
ELSE IF @km IS NULL OR @km < 0 OR @km > 300000
  SET @msg = N'Please enter the mileage in km (0 to 300,000).';
ELSE
BEGIN
  INSERT INTO rntldf.Vehicles
    (Id, CategoryId, BranchId, Brand, Model, ModelYear, PlateNumber, Color, Transmission, FuelType,
     SeatCount, Mileage, DailyPrice, Status, ImageUrl, IsFeatured, IsActive, VehicleModelId, ColorId, CreatedAt)
  SELECT NEWID(), m.CategoryId, @bid, m.Brand, m.Model, m.ModelYear, @plate, c.ColorName, m.Transmission, m.FuelType,
         m.SeatCount, @km, m.DailyPrice, N'Available', COALESCE(NULLIF(c.FrontImageUrl, N''), m.CardImageUrl), 0, 1, m.Id, c.Id, SYSDATETIMEOFFSET()
  FROM rntldf.VehicleModels m
  JOIN rntldf.VehicleModelColors c ON c.Id = @cid
  WHERE m.Id = @mid;
  SET @ok = 1;
  SET @msg = (SELECT CONCAT(N'Added: ', m.Brand, N' ', m.Model, N' (', @plate, N') at ', b.Name, N'.')
              FROM rntldf.VehicleModels m, rntldf.Branches b WHERE m.Id = @mid AND b.Id = @bid);
END
SELECT @ok AS Success, @msg AS Message;


-- ============================================================
-- 2. Edit a car
-- ============================================================
SET NOCOUNT ON;
-- Manager edits one car: plate, colour, branch, mileage, status (BRD S20)
DECLARE @id uniqueidentifier = TRY_CAST(@CarId AS uniqueidentifier);
DECLARE @cid uniqueidentifier = TRY_CAST(@ColorId AS uniqueidentifier);
DECLARE @bid uniqueidentifier = TRY_CAST(@BranchId AS uniqueidentifier);
DECLARE @plate nvarchar(20) = UPPER(LTRIM(RTRIM(ISNULL(@PlateNumber, N''))));
DECLARE @km int = TRY_CAST(NULLIF(LTRIM(RTRIM(ISNULL(@Mileage, N''))), N'') AS int);
DECLARE @st nvarchar(20) = LTRIM(RTRIM(ISNULL(@Status, N'')));
DECLARE @mid uniqueidentifier = (SELECT VehicleModelId FROM rntldf.Vehicles WHERE Id = @id AND IsActive = 1);
DECLARE @oldBranch uniqueidentifier = (SELECT BranchId FROM rntldf.Vehicles WHERE Id = @id);
DECLARE @upcoming int = (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.VehicleId = @id
                         AND r.Status IN (N'Pending', N'Confirmed', N'Active') AND r.EndDate >= SYSDATETIMEOFFSET());
DECLARE @msg nvarchar(300) = NULL;
DECLARE @ok bit = 0;

IF NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
  SET @msg = N'Only managers can edit cars.';
ELSE IF @mid IS NULL
  SET @msg = N'This car was not found or has already been removed.';
ELSE IF LEN(@plate) < 5
  SET @msg = N'Please enter the plate number (for example 34 NVR 212).';
ELSE IF EXISTS (SELECT 1 FROM rntldf.Vehicles WHERE IsActive = 1 AND Id <> @id AND UPPER(LTRIM(RTRIM(PlateNumber))) = @plate)
  SET @msg = CONCAT(N'Another car already has plate ', @plate, N'.');
ELSE IF @cid IS NULL OR NOT EXISTS (SELECT 1 FROM rntldf.VehicleModelColors WHERE Id = @cid AND VehicleModelId = @mid)
  SET @msg = N'Please choose a colour of this model.';
ELSE IF @bid IS NULL OR NOT EXISTS (SELECT 1 FROM rntldf.Branches WHERE Id = @bid)
  SET @msg = N'Please choose a branch.';
ELSE IF @km IS NULL OR @km < 0 OR @km > 300000
  SET @msg = N'Please enter the mileage in km (0 to 300,000).';
ELSE IF @st NOT IN (N'Available', N'Maintenance', N'Unavailable')
  SET @msg = N'Please choose a status.';
ELSE IF @upcoming > 0 AND (@bid <> @oldBranch OR @st <> N'Available')
  SET @msg = CONCAT(N'This car has ', @upcoming, N' upcoming or active booking(s). Finish or cancel them before moving it or taking it out of service.');
ELSE
BEGIN
  UPDATE v SET PlateNumber = @plate, ColorId = @cid, Color = c.ColorName, BranchId = @bid, Mileage = @km, Status = @st,
               ImageUrl = COALESCE(NULLIF(c.FrontImageUrl, N''), v.ImageUrl)
  FROM rntldf.Vehicles v JOIN rntldf.VehicleModelColors c ON c.Id = @cid
  WHERE v.Id = @id;
  SET @ok = 1;
  SET @msg = CONCAT(N'Saved: ', @plate, N' is now ', LOWER(@st), N' at ', (SELECT Name FROM rntldf.Branches WHERE Id = @bid), N'.');
END
SELECT @ok AS Success, @msg AS Message;


-- ============================================================
-- 3. Remove or retire a car
-- ============================================================
SET NOCOUNT ON;
-- Manager removes one car from the fleet (BRD S20).
-- A car with upcoming or active bookings cannot be removed.
-- A car that was rented before is retired (hidden everywhere, rental history kept);
-- a car that was never rented is deleted completely.
DECLARE @id uniqueidentifier = TRY_CAST(@CarId AS uniqueidentifier);
DECLARE @plate nvarchar(20) = (SELECT PlateNumber FROM rntldf.Vehicles WHERE Id = @id AND IsActive = 1);
DECLARE @upcoming int = (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.VehicleId = @id
                         AND r.Status IN (N'Pending', N'Confirmed', N'Active') AND r.EndDate >= SYSDATETIMEOFFSET());
DECLARE @history int = (SELECT COUNT(*) FROM rntldf.Reservations WHERE VehicleId = @id)
                     + (SELECT COUNT(*) FROM rntldf.ReservationArchive WHERE VehicleId = @id);
DECLARE @msg nvarchar(300) = NULL;
DECLARE @ok bit = 0;

IF NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
  SET @msg = N'Only managers can remove cars.';
ELSE IF @plate IS NULL
  SET @msg = N'This car was not found or has already been removed.';
ELSE IF @upcoming > 0
  SET @msg = CONCAT(N'Cannot remove ', @plate, N': it has ', @upcoming, N' upcoming or active booking(s). Finish or cancel them first.');
ELSE IF @history > 0
BEGIN
  UPDATE rntldf.Vehicles SET IsActive = 0, Status = N'Unavailable' WHERE Id = @id;
  SET @ok = 1;
  SET @msg = CONCAT(N'Removed ', @plate, N' from the fleet. Its ', @history, N' past rental(s) stay in the history.');
END
ELSE
BEGIN
  DELETE FROM rntldf.Vehicles WHERE Id = @id;
  SET @ok = 1;
  SET @msg = CONCAT(N'Removed ', @plate, N' from the fleet.');
END
SELECT @ok AS Success, @msg AS Message;


-- ============================================================
-- 4. Change the price or security deposit of a model
-- ============================================================
SET NOCOUNT ON;
-- Manager changes the daily price / security deposit of a car model (BRD S20). New price is used for new bookings only.
DECLARE @newPrice decimal(18,2) = TRY_CAST(@DailyPrice AS decimal(18,2));
DECLARE @newDeposit decimal(18,2) = TRY_CAST(@Deposit AS decimal(18,2));
DECLARE @msg nvarchar(200) = N'';
IF NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
  SET @msg = N'Only managers can change prices.';
ELSE IF @newPrice IS NULL OR @newPrice <= 0
  SET @msg = N'Please enter a daily price greater than 0.';
ELSE IF @newDeposit IS NULL OR @newDeposit < 0
  SET @msg = N'Please enter a valid security deposit (0 or more).';
ELSE
BEGIN
  UPDATE rntldf.VehicleModels SET DailyPrice = @newPrice, DepositAmount = @newDeposit, IsActive = CASE WHEN @Visible IN (N'Hidden', N'False', N'false', N'0') THEN 0 ELSE 1 END WHERE Id = TRY_CAST(@ModelId AS uniqueidentifier);
  UPDATE rntldf.Vehicles SET DailyPrice = @newPrice WHERE VehicleModelId = TRY_CAST(@ModelId AS uniqueidentifier);
  SET @msg = CONCAT(N'Saved: €', FORMAT(@newPrice, 'N0', 'en-US'), N' per day.');
END
SELECT @msg AS Message;


-- ============================================================
-- 5. List and search cars
-- ============================================================
-- Every car in the fleet for the manager (BRD S20). Search by plate / brand / model and filter by branch.
DECLARE @q nvarchar(100) = NULLIF(LTRIM(RTRIM(ISNULL(@Search, N''))), N'');
DECLARE @b uniqueidentifier = TRY_CAST(NULLIF(@BranchId, N'ANY') AS uniqueidentifier);
SELECT v.Id,
       v.PlateNumber,
       CONCAT(v.Brand, N' ', v.Model) AS CarName,
       ISNULL(v.Color, N'—') AS ColorName,
       b.Name AS BranchName,
       CONCAT(FORMAT(v.Mileage, 'N0', 'en-US'), N' km') AS MileageText,
       v.Status,
       CASE WHEN v.Status = N'Available' THEN 1 ELSE 0 END AS IsAvailable
FROM rntldf.Vehicles v
JOIN rntldf.Branches b ON b.Id = v.BranchId
WHERE v.IsActive = 1
  AND (@b IS NULL OR v.BranchId = @b)
  AND (@q IS NULL OR v.PlateNumber LIKE N'%' + @q + N'%' OR v.Brand LIKE N'%' + @q + N'%' OR v.Model LIKE N'%' + @q + N'%')
ORDER BY b.Name, v.Brand, v.Model, v.PlateNumber;


-- ============================================================
-- 6. Load one car
-- ============================================================
-- One car for the manager's edit / remove pop-up
DECLARE @id uniqueidentifier = TRY_CAST(@CarId AS uniqueidentifier);
SELECT TOP 1
  CAST(v.Id AS nvarchar(36)) AS CarId,
  v.PlateNumber,
  CONCAT(v.Brand, N' ', v.Model, N'  ·  ', v.PlateNumber) AS Title,
  CONCAT(N'Currently at ', b.Name, N'  ·  ',
         (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.VehicleId = v.Id AND r.Status IN (N'Pending', N'Confirmed', N'Active') AND r.EndDate >= SYSDATETIMEOFFSET()),
         N' upcoming or active booking(s)  ·  ',
         (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.VehicleId = v.Id), N' in total') AS SubTitle,
  CAST(v.VehicleModelId AS nvarchar(36)) AS ModelId,
  CAST(v.ColorId AS nvarchar(36)) AS ColorId,
  CAST(v.BranchId AS nvarchar(36)) AS BranchId,
  CAST(v.Mileage AS nvarchar(20)) AS MileageText,
  v.Status
FROM rntldf.Vehicles v
JOIN rntldf.Branches b ON b.Id = v.BranchId
WHERE v.Id = @id;


-- ============================================================
-- 7. Load one model
-- ============================================================
SET NOCOUNT ON;
-- One car model for the manager's price editor (BRD S20)
SELECT TOP 1
  m.Id,
  CONCAT(m.Brand, N' ', m.Model) AS Title,
  CONCAT(ISNULL(c.Name, N'—'), N'  ·  ', m.ModelYear, N'  ·  ', (SELECT COUNT(*) FROM rntldf.Vehicles v WHERE v.VehicleModelId = m.Id), N' cars in the fleet') AS SubTitle,
  m.DailyPrice,
  m.DepositAmount,
  CAST(ISNULL(m.IsActive, 1) AS bit) AS IsActive
FROM rntldf.VehicleModels m
LEFT JOIN rntldf.VehicleCategories c ON c.Id = m.CategoryId
WHERE m.Id = TRY_CAST(@ModelId AS uniqueidentifier);


-- ============================================================
-- 8. List models
-- ============================================================
SELECT m.Id, m.Brand, m.Model, CAST(m.ModelYear AS nvarchar(4)) AS YearText,
       ISNULL(c.Name, N'—') AS CategoryName,
       CONCAT(N'€', FORMAT(m.DailyPrice, 'N0', 'en-US')) AS PriceText,
       CONCAT(N'€', FORMAT(m.DepositAmount, 'N0', 'en-US')) AS DepositText,
       m.DailyPrice, m.DepositAmount, m.IsActive,
       CASE WHEN m.IsActive = 1 THEN N'Active' ELSE N'Hidden' END AS StatusText,
       (SELECT COUNT(*) FROM rntldf.Vehicles v WHERE v.VehicleModelId = m.Id AND v.IsActive = 1) AS CarsCount,
       CONCAT((SELECT COUNT(*) FROM rntldf.Vehicles v WHERE v.VehicleModelId = m.Id AND v.IsActive = 1), N' cars') AS CarsText
FROM rntldf.VehicleModels m
LEFT JOIN rntldf.VehicleCategories c ON c.Id = m.CategoryId
ORDER BY m.Brand, m.Model;


-- ============================================================
-- 9. List categories
-- ============================================================
select "t1"."Id", "t1"."Name", "t1"."Description", "t1"."BaseDailyPrice", "t1"."DepositAmount" from [rntldf].[VehicleCategories] AS "t1"
ORDER BY
"t1"."BaseDailyPrice" ASC


-- ============================================================
-- 10. Fleet summary figures
-- ============================================================
SELECT
  CAST((SELECT COUNT(*) FROM rntldf.Branches WHERE IsActive = 1) AS nvarchar(10)) AS BranchesText,
  CONCAT((SELECT COUNT(*) FROM rntldf.Branches WHERE IsActive = 0), N' closed') AS BranchesSub,
  CAST((SELECT COUNT(*) FROM rntldf.VehicleModels WHERE IsActive = 1) AS nvarchar(10)) AS ModelsText,
  CONCAT((SELECT COUNT(DISTINCT Brand) FROM rntldf.VehicleModels), N' brands') AS ModelsSub,
  CAST((SELECT COUNT(*) FROM rntldf.VehicleCategories) AS nvarchar(10)) AS CategoriesText,
  CONCAT(N'from €', FORMAT((SELECT MIN(DailyPrice) FROM rntldf.VehicleModels WHERE IsActive = 1), 'N0', 'en-US'), N' to €', FORMAT((SELECT MAX(DailyPrice) FROM rntldf.VehicleModels WHERE IsActive = 1), 'N0', 'en-US'), N' a day') AS PriceRangeText,
  CONCAT(N'€', FORMAT((SELECT AVG(DailyPrice) FROM rntldf.VehicleModels WHERE IsActive = 1), 'N0', 'en-US')) AS AvgPriceText,
  CAST((SELECT COUNT(*) FROM rntldf.Vehicles WHERE IsActive = 1) AS nvarchar(10)) AS CarsText;


-- ============================================================
-- 11. Models to choose from
-- ============================================================
-- Car models for the manager's "Add a new car" form (BRD S20)
SELECT CAST(m.Id AS nvarchar(36)) AS Value,
       CONCAT(m.Brand, N' ', m.Model, N'  ·  ', m.ModelYear, N'  ·  €', FORMAT(m.DailyPrice, 'N0'), N' / day') AS Label
FROM rntldf.VehicleModels m
WHERE m.IsActive = 1
ORDER BY m.Brand, m.Model;


-- ============================================================
-- 12. Colours of the chosen model
-- ============================================================
-- Colours of the chosen model for the "Add a new car" form
SELECT CAST(c.Id AS nvarchar(36)) AS Value, c.ColorName AS Label
FROM rntldf.VehicleModelColors c
WHERE c.IsActive = 1 AND c.VehicleModelId = TRY_CAST(@ModelId AS uniqueidentifier)
ORDER BY c.SortOrder, c.ColorName;


-- ============================================================
-- 13. Branch filter
-- ============================================================
-- Branch filter for the manager's car list: "All branches" + every branch (open or closed)
SELECT Value, Label FROM (
  SELECT 0 AS Ord, N'ANY' AS Value, N'All branches' AS Label
  UNION ALL
  SELECT 1, CAST(Id AS nvarchar(36)), CASE WHEN IsActive = 1 THEN Name ELSE Name + N' (closed)' END FROM rntldf.Branches
) t ORDER BY Ord, Label;


-- ============================================================
-- 14. List branches
-- ============================================================
select "t1"."Id", "t1"."Name", "t1"."City", "t1"."Address", "t1"."PhoneNumber", "t1"."IsActive" from [rntldf].[Branches] AS "t1"
ORDER BY
"t1"."Name" ASC


-- ============================================================
-- 15. Load one branch
-- ============================================================
select "t1"."Id", "t1"."Name", "t1"."City", "t1"."Address", "t1"."PhoneNumber", "t1"."IsActive" from [rntldf].[Branches] AS "t1"
WHERE
"t1"."Name" = @BranchName


-- ============================================================
-- 16. Save a branch
-- ============================================================
-- @Username is the signed-in manager
IF EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
BEGIN
UPDATE [rntldf].[Branches]
  SET [Address] = @Address, [City] = @City, [Name] = @Name, [IsActive] = @IsActive, [PhoneNumber] = @PhoneNumber WHERE [Id] = @Id
  IF @@ROWCOUNT = 0
  BEGIN
    INSERT INTO [rntldf].[Branches] ([Address], [City], [Name], [Id], [IsActive], [PhoneNumber])
    VALUES(@Address, @City, @Name, @Id, @IsActive, @PhoneNumber)
  END
END
