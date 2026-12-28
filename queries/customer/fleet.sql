-- NOVARO Car Rental | Fleet: search and filter the cars
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Search the fleet by brand, type, branch, price and colour
-- ============================================================
WITH f AS (
  SELECT vm.Id, vm.SortOrder, vm.Brand, vm.Model, vm.DailyPrice, vm.HorsePower, vm.ModelYear, vm.BrandLogoUrl, vm.FleetCardImageUrl, cat.Name AS Category,
    (SELECT TOP 1 c.Id FROM rntldf.VehicleModelColors c
      WHERE c.VehicleModelId = vm.Id AND c.IsActive = 1
        AND (ISNULL(@ColorFamily, N'') = N'' OR c.ColorFamily = @ColorFamily)
        AND (ISNULL(@BranchId, N'') = N'' OR EXISTS (SELECT 1 FROM rntldf.Vehicles v2 WHERE v2.ColorId = c.Id AND v2.IsActive = 1 AND CAST(v2.BranchId AS nvarchar(36)) = @BranchId))
      ORDER BY c.SortOrder) AS PickColorId
  FROM rntldf.VehicleModels vm
  JOIN rntldf.VehicleCategories cat ON cat.Id = vm.CategoryId
  WHERE vm.IsActive = 1
    -- only models that have at least one car in an open branch (closed branches are hidden from customers)
    AND EXISTS (SELECT 1 FROM rntldf.Vehicles va JOIN rntldf.Branches ba ON ba.Id = va.BranchId AND ba.IsActive = 1 WHERE va.VehicleModelId = vm.Id AND va.IsActive = 1)
    AND (ISNULL(@Brand, N'') = N'' OR vm.Brand = @Brand)
    AND (ISNULL(@CategoryId, N'') = N'' OR CAST(vm.CategoryId AS nvarchar(36)) = @CategoryId)
    AND (ISNULL(@BranchId, N'') = N'' OR EXISTS (SELECT 1 FROM rntldf.Vehicles v WHERE v.VehicleModelId = vm.Id AND v.IsActive = 1 AND CAST(v.BranchId AS nvarchar(36)) = @BranchId))
    AND (ISNULL(@PriceBand, 0) = 0
      OR (@PriceBand = 1 AND vm.DailyPrice < 300)
      OR (@PriceBand = 2 AND vm.DailyPrice >= 300 AND vm.DailyPrice < 500)
      OR (@PriceBand = 3 AND vm.DailyPrice >= 500 AND vm.DailyPrice < 700)
      OR (@PriceBand = 4 AND vm.DailyPrice >= 700))
)
SELECT f.SortOrder AS ModelNo, f.Brand, f.Model, f.Category,
  CONCAT(N'From €', FORMAT(f.DailyPrice, 'N0'), N' / day') AS PriceText,
  f.BrandLogoUrl, c.ColorName,
  CASE WHEN ISNULL(@ColorFamily, N'') = N'' THEN N'' ELSE c.ColorName END AS SelColor,
  CASE WHEN ISNULL(@ColorFamily, N'') = N'' AND f.FleetCardImageUrl IS NOT NULL THEN f.FleetCardImageUrl ELSE ISNULL(c.CutoutImage, c.FrontImageUrl) END AS CardImage
FROM f
JOIN rntldf.VehicleModelColors c ON c.Id = f.PickColorId
ORDER BY
  CASE WHEN @SortBy = 2 THEN f.DailyPrice END ASC,
  CASE WHEN @SortBy = 3 THEN f.DailyPrice END DESC,
  CASE WHEN @SortBy = 4 THEN f.HorsePower END DESC,
  CASE WHEN @SortBy = 5 THEN f.ModelYear END DESC,
  f.SortOrder


-- ============================================================
-- 2. Message to show when no car matches the filters
-- ============================================================
SELECT CASE WHEN COUNT(*) = 0 THEN N'No cars found matching your filters. Try changing or clearing them.' ELSE N'' END AS Msg
FROM rntldf.VehicleModels vm
WHERE vm.IsActive = 1
  AND (ISNULL(@Brand, N'') = N'' OR vm.Brand = @Brand)
  AND (ISNULL(@CategoryId, N'') = N'' OR CAST(vm.CategoryId AS nvarchar(36)) = @CategoryId)
  AND (ISNULL(@BranchId, N'') = N'' OR EXISTS (SELECT 1 FROM rntldf.Vehicles v WHERE v.VehicleModelId = vm.Id AND v.IsActive = 1 AND CAST(v.BranchId AS nvarchar(36)) = @BranchId))
  AND (ISNULL(@ColorFamily, N'') = N'' OR EXISTS (SELECT 1 FROM rntldf.VehicleModelColors c JOIN rntldf.Vehicles v3 ON v3.ColorId = c.Id AND v3.IsActive = 1 WHERE c.VehicleModelId = vm.Id AND c.IsActive = 1 AND c.ColorFamily = @ColorFamily AND (ISNULL(@BranchId, N'') = N'' OR CAST(v3.BranchId AS nvarchar(36)) = @BranchId)))
  AND (ISNULL(@PriceBand, 0) = 0 OR (@PriceBand = 1 AND vm.DailyPrice < 300) OR (@PriceBand = 2 AND vm.DailyPrice >= 300 AND vm.DailyPrice < 500) OR (@PriceBand = 3 AND vm.DailyPrice >= 500 AND vm.DailyPrice < 700) OR (@PriceBand = 4 AND vm.DailyPrice >= 700))


-- ============================================================
-- 3. Filter options: brands
-- ============================================================
SELECT DISTINCT Brand AS Value, Brand AS Label FROM rntldf.VehicleModels WHERE IsActive = 1 ORDER BY Brand


-- ============================================================
-- 4. Filter options: vehicle types
-- ============================================================
SELECT CAST(Id AS nvarchar(36)) AS Value, Name AS Label FROM rntldf.VehicleCategories WHERE IsActive = 1 ORDER BY Name


-- ============================================================
-- 5. Filter options: branches
-- ============================================================
SELECT CAST(Id AS nvarchar(36)) AS Value, Name AS Label FROM rntldf.Branches WHERE IsActive = 1 ORDER BY Name


-- ============================================================
-- 6. Filter options: colours
-- ============================================================
SELECT ColorFamily AS Value, ColorFamily AS Label, COUNT(DISTINCT VehicleModelId) AS Models FROM rntldf.VehicleModelColors WHERE IsActive = 1 AND ColorFamily IS NOT NULL GROUP BY ColorFamily ORDER BY ColorFamily
