-- NOVARO Car Rental | Car details: colours, photos and availability
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Check availability for the chosen dates, colour and branch
-- ============================================================
DECLARE @no int = CASE WHEN ISNULL(@ModelNo, 0) < 1 THEN 1 ELSE @ModelNo END;
DECLARE @anyBranch bit = CASE WHEN ISNULL(@BranchId, N'') IN (N'', N'ANY') THEN 1 ELSE 0 END;
DECLARE @days int = CASE WHEN @StartDate IS NULL OR @EndDate IS NULL OR @EndDate <= @StartDate THEN 0
                         ELSE CEILING(DATEDIFF(MINUTE, @StartDate, @EndDate) / 1440.0) END;
DECLARE @car nvarchar(200) = (SELECT TOP 1 Brand + N' ' + Model FROM rntldf.VehicleModels WHERE SortOrder = @no);
DECLARE @branchName nvarchar(200) = (SELECT TOP 1 Name FROM rntldf.Branches WHERE @anyBranch = 0 AND CAST(Id AS nvarchar(36)) = @BranchId);

WITH pick AS (
  SELECT TOP 1 v.Id AS VehicleId, b.Id AS BranchId, b.Name AS BranchName, b.Address AS BranchAddress,
         m.DailyPrice, m.DepositAmount, col.ColorName
  FROM rntldf.Vehicles v
  JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
  JOIN rntldf.VehicleModelColors col ON col.Id = v.ColorId
  JOIN rntldf.Branches b ON b.Id = v.BranchId AND b.IsActive = 1
  WHERE m.SortOrder = @no
    AND v.IsActive = 1 AND v.Status NOT IN ('Maintenance','Unavailable')
    AND (ISNULL(@ColorName, N'') = N'' OR col.ColorName = @ColorName)
    AND (@anyBranch = 1 OR CAST(v.BranchId AS nvarchar(36)) = @BranchId)
    AND @days > 0
    AND NOT EXISTS (SELECT 1 FROM rntldf.Reservations r
                    WHERE r.VehicleId = v.Id AND r.Status IN ('Pending','Confirmed','Active')
                      -- an unpaid booking only holds the car for 30 minutes (BR-13)
                      AND NOT (r.Status = 'Pending' AND r.CreatedAt < DATEADD(MINUTE, -30, SYSDATETIMEOFFSET())
                               AND NOT EXISTS (SELECT 1 FROM rntldf.Payments pay WHERE pay.ReservationId = r.Id AND pay.Status = N'Paid'))
                      AND r.StartDate < @EndDate AND r.EndDate > @StartDate)
  ORDER BY b.Name, v.PlateNumber
)
SELECT
  CASE WHEN p.VehicleId IS NULL THEN 0 ELSE 1 END AS Found,
  CAST(p.VehicleId AS nvarchar(36)) AS VehicleId,
  CAST(p.BranchId AS nvarchar(36)) AS BranchId,
  p.BranchName, p.BranchAddress, p.ColorName,
  @days AS Days,
  ISNULL(p.DailyPrice, 0) * @days AS TotalPrice,
  ISNULL(p.DepositAmount, 0) AS DepositAmount,
  CASE
    WHEN @days = 0 THEN N'Please choose valid pickup and return dates.'
    WHEN p.VehicleId IS NULL THEN CONCAT(N'Sorry, no ', @car,
         CASE WHEN ISNULL(@ColorName, N'') = N'' THEN N'' ELSE N' in ' + @ColorName END,
         N' is available ', CASE WHEN @anyBranch = 1 THEN N'at any branch' ELSE N'at ' + ISNULL(@branchName, N'this branch') END,
         N' for these dates. Please try other dates', CASE WHEN @anyBranch = 1 THEN N'.' ELSE N' or another branch.' END)
    ELSE CONCAT(N'Good news! Your ', @car, N' is available at ', p.BranchName, N'.')
  END AS Message
FROM (SELECT 1 AS x) d
LEFT JOIN pick p ON 1 = 1


-- ============================================================
-- 2. Details of one car model
-- ============================================================
SELECT TOP 1
 vm.Id AS ModelId,
 vm.SortOrder AS ModelNo,
 vm.Brand,
 vm.Model,
 vm.Brand + ' ' + vm.Model AS FullName,
 cat.Name AS Category,
 vm.ModelYear,
 vm.Description,
 vm.DailyPrice,
 vm.DepositAmount,
 CONCAT(N'€', FORMAT(vm.DailyPrice, 'N0'), N' / day') AS PriceText,
 CONCAT(N'From €', FORMAT(vm.DailyPrice, 'N0'), N' / day') AS FromPriceText,
 CONCAT(N'€', FORMAT(vm.DepositAmount, 'N0'), N' refundable deposit') AS DepositText,
 vm.Engine,
 CONCAT(vm.HorsePower, N' HP') AS PowerText,
 vm.Transmission,
 vm.SeatCount,
 CONCAT(vm.SeatCount, N' seats') AS SeatsText,
 CONCAT(FORMAT(vm.ZeroTo60, '0.0'), N's') AS ZeroTo60Text,
 vm.Drivetrain,
 vm.FuelType,
 vm.Luggage,
 CONCAT(vm.TopSpeedKmh, N' km/h') AS TopSpeedText,
 vm.CardImageUrl,
 vm.BrandLogoUrl,
 (SELECT COUNT(*) FROM rntldf.Vehicles v JOIN rntldf.Branches b ON b.Id = v.BranchId AND b.IsActive = 1 WHERE v.VehicleModelId = vm.Id AND v.IsActive = 1 AND v.Status NOT IN ('Maintenance','Unavailable')) AS FleetSize -- cars in open branches only
FROM rntldf.VehicleModels vm
JOIN rntldf.VehicleCategories cat ON cat.Id = vm.CategoryId
WHERE vm.IsActive = 1 AND vm.SortOrder = CASE WHEN ISNULL(@ModelNo, 0) < 1 THEN 1 ELSE @ModelNo END


-- ============================================================
-- 3. Colours of a model, with how many cars are free in each
-- ============================================================
DECLARE @no int = CASE WHEN ISNULL(@ModelNo, 0) < 1 THEN 1 ELSE @ModelNo END;
WITH units AS (
  SELECT v.ColorId,
         CASE WHEN EXISTS (
           SELECT 1 FROM rntldf.Reservations r
           WHERE r.VehicleId = v.Id
             AND r.Status IN ('Pending','Confirmed','Active')
             AND @StartDate IS NOT NULL AND @EndDate IS NOT NULL
             AND r.StartDate < @EndDate AND r.EndDate > @StartDate)
         THEN 0 ELSE 1 END AS IsFree
  FROM rntldf.Vehicles v
  WHERE v.IsActive = 1 AND v.Status NOT IN ('Maintenance','Unavailable')
    AND (ISNULL(@BranchId, N'') IN (N'', N'ANY') OR CAST(v.BranchId AS nvarchar(36)) = @BranchId)
)
SELECT
  col.Id AS ColorId,
  col.ColorName,
  col.ColorHex,
  col.ExteriorImageUrl,
  col.SortOrder,
  COUNT(u.ColorId) AS TotalQty,
  ISNULL(SUM(u.IsFree), 0) AS AvailableQty,
  CONCAT(col.ColorName, N'  ·  ', ISNULL(SUM(u.IsFree), 0), N' available') AS ColorLabel
FROM rntldf.VehicleModels vm
JOIN rntldf.VehicleModelColors col ON col.VehicleModelId = vm.Id AND col.IsActive = 1
LEFT JOIN units u ON u.ColorId = col.Id
WHERE vm.SortOrder = @no
GROUP BY col.Id, col.ColorName, col.ColorHex, col.ExteriorImageUrl, col.SortOrder
ORDER BY col.SortOrder


-- ============================================================
-- 4. Photos of a model in the chosen colour
-- ============================================================
DECLARE @no int = CASE WHEN ISNULL(@ModelNo, 0) < 1 THEN 1 ELSE @ModelNo END;
DECLARE @mid uniqueidentifier = (SELECT Id FROM rntldf.VehicleModels WHERE SortOrder = @no);
DECLARE @cid uniqueidentifier = (
  SELECT TOP 1 Id FROM rntldf.VehicleModelColors
  WHERE VehicleModelId = @mid AND IsActive = 1
  ORDER BY CASE WHEN ColorName = @ColorName THEN 0 ELSE 1 END, SortOrder);
SELECT
  c.ColorName,
  CAST(c.Id AS nvarchar(36)) AS ColorId,
  c.FrontImageUrl AS Img1,
  c.SideImageUrl AS Img2,
  c.RearImageUrl AS Img3,
  m.InteriorImageUrl AS Img4
FROM rntldf.VehicleModelColors c
JOIN rntldf.VehicleModels m ON m.Id = c.VehicleModelId
WHERE c.Id = @cid


-- ============================================================
-- 5. Branches to choose from
-- ============================================================
DECLARE @no int = CASE WHEN ISNULL(@ModelNo, 0) < 1 THEN 1 ELSE @ModelNo END;
SELECT Value, Label, Address FROM (
  SELECT 0 AS Ord, N'ANY' AS Value, N'Any branch (does not matter)' AS Label, N'We will find an available car at any NOVARO branch' AS Address
  UNION ALL
  SELECT 1, CAST(b.Id AS nvarchar(36)), b.Name, b.Address
  FROM rntldf.Branches b
  WHERE b.IsActive = 1
    AND EXISTS (SELECT 1 FROM rntldf.Vehicles v
                JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
                JOIN rntldf.VehicleModelColors c ON c.Id = v.ColorId
                WHERE m.SortOrder = @no AND v.BranchId = b.Id AND v.IsActive = 1
                  AND (ISNULL(@ColorName, N'') = N'' OR c.ColorName = @ColorName))
) t
ORDER BY Ord, Label
