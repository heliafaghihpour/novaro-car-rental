-- NOVARO Car Rental | About page: live figures
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Fleet and branch figures
-- ============================================================
SET NOCOUNT ON;
-- About NOVARO: live figures shown on the About page
DECLARE @cars int = (SELECT COUNT(*) FROM rntldf.Vehicles WHERE IsActive = 1);
DECLARE @models int = (SELECT COUNT(*) FROM rntldf.VehicleModels WHERE IsActive = 1);
DECLARE @brands int = (SELECT COUNT(DISTINCT Brand) FROM rntldf.VehicleModels WHERE IsActive = 1);
DECLARE @branches int = (SELECT COUNT(*) FROM rntldf.Branches WHERE IsActive = 1);
DECLARE @colours int = (SELECT COUNT(*) FROM rntldf.VehicleModelColors WHERE IsActive = 1);
DECLARE @minPrice int = (SELECT CAST(MIN(DailyPrice) AS int) FROM rntldf.VehicleModels WHERE IsActive = 1);
DECLARE @maxHp int = (SELECT MAX(HorsePower) FROM rntldf.VehicleModels WHERE IsActive = 1);
SELECT
  @cars AS Cars, @models AS Models, @brands AS Marques, @branches AS Branches, @colours AS Colours, @minPrice AS MinPrice, @maxHp AS MaxHp,
  CONCAT(@cars, N' cars') AS CarsChip,
  CONCAT(@brands, N' marques') AS MarquesChip,
  CONCAT(@branches, N' Istanbul branches') AS BranchesChip,
  CONCAT(N'Today our curated fleet of ', @models, N' models from ', @brands, N' marques is spread across ', @branches, N' branches, from Istanbul Airport and Sabiha Gökçen to Nişantaşı and Bağdat Avenue, including dedicated Porsche and Lamborghini centres.') AS StoryText,
  CONCAT(N'A car for every occasion, from €', @minPrice) AS RateTitle,
  CONCAT(@brands, N' houses of automotive excellence') AS MarquesTitle,
  CONCAT(@branches, N' branches across Istanbul') AS BranchesTitle,
  CONCAT(@cars, N' cars across ', @branches, N' Istanbul branches, from €', @minPrice, N' per day.') AS CtaText,
  (SELECT TOP 1 c.FrontImageUrl FROM rntldf.VehicleModelColors c JOIN rntldf.VehicleModels m ON m.Id = c.VehicleModelId WHERE m.Brand = N'FERRARI' AND c.FrontImageUrl LIKE N'https%' ORDER BY c.SortOrder) AS HeroImage,
  (SELECT TOP 1 REPLACE(c.FrontImageUrl, N'/1280px-', N'/960px-') FROM rntldf.VehicleModelColors c JOIN rntldf.VehicleModels m ON m.Id = c.VehicleModelId WHERE m.Brand = N'ROLLS-ROYCE' AND c.FrontImageUrl LIKE N'https%' ORDER BY c.SortOrder) AS StoryImage;


-- ============================================================
-- 2. Cars per category
-- ============================================================
SET NOCOUNT ON;
-- About NOVARO: cars per category (chart)
DECLARE @total int = (SELECT COUNT(*) FROM rntldf.Vehicles WHERE IsActive = 1);
SELECT c.Name AS Category, COUNT(v.Id) AS Cars,
  CAST(ROUND(COUNT(v.Id) * 100.0 / NULLIF(@total, 0), 0) AS int) AS Pct,
  CONCAT(COUNT(v.Id), N' cars · ', CAST(ROUND(COUNT(v.Id) * 100.0 / NULLIF(@total, 0), 0) AS int), N'%') AS Label
FROM rntldf.VehicleCategories c
JOIN rntldf.VehicleModels m ON m.CategoryId = c.Id
JOIN rntldf.Vehicles v ON v.VehicleModelId = m.Id AND v.IsActive = 1
GROUP BY c.Name
ORDER BY COUNT(v.Id) DESC;


-- ============================================================
-- 3. Cars per price band
-- ============================================================
SET NOCOUNT ON;
-- About NOVARO: cars per daily-rate band (chart)
DECLARE @total int = (SELECT COUNT(*) FROM rntldf.Vehicles WHERE IsActive = 1);
SELECT x.Name AS Band, COUNT(v.Id) AS Cars,
  CAST(ROUND(COUNT(v.Id) * 100.0 / NULLIF(@total, 0), 0) AS int) AS Pct,
  CONCAT(COUNT(v.Id), N' cars') AS Label
FROM (VALUES (1, N'Under €300 / day', 0, 300), (2, N'€300 – €499 / day', 300, 500), (3, N'€500 – €699 / day', 500, 700), (4, N'€700 and above / day', 700, 100000)) x(SortNo, Name, Lo, Hi)
LEFT JOIN rntldf.VehicleModels m ON m.DailyPrice >= x.Lo AND m.DailyPrice < x.Hi AND m.IsActive = 1
LEFT JOIN rntldf.Vehicles v ON v.VehicleModelId = m.Id AND v.IsActive = 1
GROUP BY x.SortNo, x.Name
ORDER BY x.SortNo;


-- ============================================================
-- 4. Signature cars
-- ============================================================
SET NOCOUNT ON;
-- About NOVARO: signature cars
SELECT CONCAT(m.Brand, N' ', m.Model) AS CarName, m.FleetCardImageUrl AS Image,
  CONCAT(N'From €', CAST(m.DailyPrice AS int), N' / day · ', m.HorsePower, N' hp') AS Detail
FROM rntldf.VehicleModels m
WHERE m.IsActive = 1 AND m.FleetCardImageUrl IS NOT NULL
ORDER BY m.SortOrder;


-- ============================================================
-- 5. Brand logos
-- ============================================================
SET NOCOUNT ON;
-- About NOVARO: brand logos
SELECT Brand, MIN(BrandLogoUrl) AS Logo
FROM rntldf.VehicleModels
WHERE IsActive = 1 AND BrandLogoUrl IS NOT NULL
GROUP BY Brand
ORDER BY MIN(SortOrder);


-- ============================================================
-- 6. Branches
-- ============================================================
SET NOCOUNT ON;
-- About NOVARO: branches with phone and the number of cars
SELECT br.Name AS BranchName, ISNULL(br.Address, N'') AS Address,
  CONCAT(COUNT(v.Id), N' cars available') AS CarsText,
  CONCAT(N'☎  ', ISNULL(NULLIF(br.PhoneNumber, N''), N'—')) AS PhoneText
FROM rntldf.Branches br
LEFT JOIN rntldf.Vehicles v ON v.BranchId = br.Id AND v.IsActive = 1
WHERE br.IsActive = 1
GROUP BY br.Name, br.Address, br.PhoneNumber
ORDER BY br.Name;
