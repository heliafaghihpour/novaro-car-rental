-- NOVARO Car Rental | Manager dashboard
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Key figures compared with the previous period
-- ============================================================
SET NOCOUNT ON;
-- Manager dashboard. @Days = period length (30 / 90 / 365), @Branch = branch name or 'All branches'
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @d int = CASE WHEN ISNULL(@Days, 0) <= 0 THEN 30 ELSE @Days END;
DECLARE @from datetimeoffset = DATEADD(DAY, -@d, @now);
DECLARE @br nvarchar(150) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Branch, N''))), N''), N'All branches');
DECLARE @rev decimal(18,2) = 0;
DECLARE @revP decimal(18,2) = 0;
DECLARE @bk int = 0;
DECLARE @bkP int = 0;
DECLARE @canc int = 0;
DECLARE @carDays float = 0;
DECLARE @fleet int = 0;
DECLARE @road int = 0;
;WITH b AS (
  -- live bookings: revenue = payments actually collected
  SELECT r.ReservationNumber AS Num, r.VehicleId, r.PickupBranchId AS BranchId, r.StartDate, r.EndDate, r.CreatedAt, r.Status, r.TotalPrice,
         ISNULL(pay.Paid, 0) AS Revenue
  FROM rntldf.Reservations r
  OUTER APPLY (SELECT SUM(p.Amount) AS Paid FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid') pay
  UNION ALL
  -- earlier bookings (archive): completed ones were paid in full, cancelled ones were refunded
  SELECT a.ReservationNumber, a.VehicleId, a.BranchId, a.StartDate, a.EndDate, a.CreatedAt, a.Status, a.TotalPrice,
         CASE WHEN a.Status = N'Completed' THEN a.TotalPrice ELSE 0 END
  FROM rntldf.ReservationArchive a
), f AS (
  SELECT b.*, br.Name AS BranchName FROM b JOIN rntldf.Branches br ON br.Id = b.BranchId
  WHERE @br IS NULL OR br.Name = @br
)SELECT
  @rev  = ISNULL(SUM(CASE WHEN StartDate >= @from AND StartDate < @now THEN Revenue END), 0),
  @revP = ISNULL(SUM(CASE WHEN StartDate >= DATEADD(DAY, -@d, @from) AND StartDate < @from THEN Revenue END), 0),
  @bk   = COUNT(CASE WHEN StartDate >= @from AND StartDate < @now THEN 1 END),
  @bkP  = COUNT(CASE WHEN StartDate >= DATEADD(DAY, -@d, @from) AND StartDate < @from THEN 1 END),
  @canc = COUNT(CASE WHEN StartDate >= @from AND StartDate < @now AND Status = N'Cancelled' THEN 1 END),
  @carDays = ISNULL(SUM(CASE WHEN Status <> N'Cancelled' AND EndDate > @from AND StartDate < @now
             THEN DATEDIFF(MINUTE, CASE WHEN StartDate > @from THEN StartDate ELSE @from END, CASE WHEN EndDate < @now THEN EndDate ELSE @now END) / 1440.0 END), 0)
FROM f;
SELECT @fleet = COUNT(*) FROM rntldf.Vehicles v JOIN rntldf.Branches br ON br.Id = v.BranchId WHERE v.IsActive = 1 AND (@br IS NULL OR br.Name = @br);
SELECT @road = COUNT(*) FROM rntldf.Reservations r JOIN rntldf.Branches br ON br.Id = r.PickupBranchId WHERE r.Status = N'Active' AND (@br IS NULL OR br.Name = @br);
DECLARE @util int = CASE WHEN @fleet = 0 THEN 0 ELSE CAST(ROUND(@carDays * 100.0 / (@fleet * @d), 0) AS int) END;
DECLARE @nonCanc int = @bk - @canc;
SELECT
  FORMAT(@now, 'dddd, d MMMM yyyy', 'en-US') AS TodayText,
  CONCAT(CASE @d WHEN 30 THEN N'Last 30 days' WHEN 90 THEN N'Last 90 days' WHEN 365 THEN N'Last 12 months' ELSE CONCAT(N'Last ', @d, N' days') END, N'  ·  ', ISNULL(@br, N'All branches')) AS PeriodText,
  CONCAT(N'€', FORMAT(@rev, 'N0', 'en-US')) AS RevenueText,
  CASE WHEN @revP = 0 THEN N'No earlier data to compare' ELSE CONCAT(CASE WHEN @rev >= @revP THEN NCHAR(9650) ELSE NCHAR(9660) END, N' ', FORMAT(ABS(@rev - @revP) * 100.0 / @revP, 'N1', 'en-US'), N'% vs previous ', @d, N' days') END AS RevenueDelta,
  FORMAT(@bk, 'N0', 'en-US') AS BookingsText,
  CASE WHEN @bkP = 0 THEN N'No earlier data to compare' ELSE CONCAT(CASE WHEN @bk >= @bkP THEN NCHAR(9650) ELSE NCHAR(9660) END, N' ', FORMAT(ABS(@bk - @bkP) * 100.0 / @bkP, 'N1', 'en-US'), N'% vs previous ', @d, N' days') END AS BookingsDelta,
  CAST(@road AS nvarchar(10)) AS OnRoadText,
  CONCAT(N'of ', @fleet, N' cars in the fleet') AS OnRoadSub,
  CONCAT(@util, N'%') AS UtilText,
  @util AS UtilPct,
  CONCAT(FORMAT(@carDays, 'N0', 'en-US'), N' rental days in the period') AS UtilSub,
  CONCAT(N'€', FORMAT(CASE WHEN @nonCanc = 0 THEN 0 ELSE @rev / @nonCanc END, 'N0', 'en-US')) AS AvgText,
  N'per completed or active booking' AS AvgSub,
  CONCAT(FORMAT(CASE WHEN @bk = 0 THEN 0 ELSE @canc * 100.0 / @bk END, 'N1', 'en-US'), N'%') AS CancelText,
  CONCAT(@canc, N' of ', @bk, N' bookings cancelled') AS CancelSub;


-- ============================================================
-- 2. Revenue over time
-- ============================================================
SET NOCOUNT ON;
-- Manager dashboard. @Days = period length (30 / 90 / 365), @Branch = branch name or 'All branches'
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @d int = CASE WHEN ISNULL(@Days, 0) <= 0 THEN 30 ELSE @Days END;
DECLARE @from datetimeoffset = DATEADD(DAY, -@d, @now);
DECLARE @br nvarchar(150) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Branch, N''))), N''), N'All branches');
DECLARE @g char(1) = CASE WHEN @d <= 31 THEN 'd' WHEN @d <= 120 THEN 'w' ELSE 'm' END;
DECLARE @f0 date = CAST(@from AS date);
DECLARE @n0 date = CAST(@now AS date);
;WITH b AS (
  -- live bookings: revenue = payments actually collected
  SELECT r.ReservationNumber AS Num, r.VehicleId, r.PickupBranchId AS BranchId, r.StartDate, r.EndDate, r.CreatedAt, r.Status, r.TotalPrice,
         ISNULL(pay.Paid, 0) AS Revenue
  FROM rntldf.Reservations r
  OUTER APPLY (SELECT SUM(p.Amount) AS Paid FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid') pay
  UNION ALL
  -- earlier bookings (archive): completed ones were paid in full, cancelled ones were refunded
  SELECT a.ReservationNumber, a.VehicleId, a.BranchId, a.StartDate, a.EndDate, a.CreatedAt, a.Status, a.TotalPrice,
         CASE WHEN a.Status = N'Completed' THEN a.TotalPrice ELSE 0 END
  FROM rntldf.ReservationArchive a
), f AS (
  SELECT b.*, br.Name AS BranchName FROM b JOIN rntldf.Branches br ON br.Id = b.BranchId
  WHERE @br IS NULL OR br.Name = @br
), cur AS (SELECT * FROM f WHERE StartDate >= @from AND StartDate < @now)
, k AS (
  SELECT CASE @g WHEN 'd' THEN CAST(StartDate AS date)
                 WHEN 'w' THEN DATEADD(DAY, -(DATEDIFF(DAY, '19000101', CAST(StartDate AS date)) % 7), CAST(StartDate AS date))
                 ELSE DATEFROMPARTS(YEAR(StartDate), MONTH(StartDate), 1) END AS Bucket, Revenue
  FROM cur
), nums AS (SELECT TOP (400) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i FROM sys.all_objects
), cal AS (
  SELECT DISTINCT CASE @g WHEN 'd' THEN DATEADD(DAY, i, @f0)
                          WHEN 'w' THEN DATEADD(DAY, -(DATEDIFF(DAY, '19000101', DATEADD(DAY, i, @f0)) % 7), DATEADD(DAY, i, @f0))
                          ELSE DATEFROMPARTS(YEAR(DATEADD(DAY, i, @f0)), MONTH(DATEADD(DAY, i, @f0)), 1) END AS Bucket
  FROM nums WHERE DATEADD(DAY, i, @f0) <= @n0 AND (@g <> 'd' OR i > 0)
)
SELECT FORMAT(c.Bucket, CASE @g WHEN 'm' THEN 'MMM yyyy' ELSE 'd MMM' END, 'en-US') AS Label,
       CAST(ISNULL(SUM(k.Revenue), 0) AS int) AS Revenue,
       COUNT(k.Bucket) AS Bookings
FROM cal c LEFT JOIN k ON k.Bucket = c.Bucket
GROUP BY c.Bucket
ORDER BY c.Bucket;


-- ============================================================
-- 3. Bookings by status
-- ============================================================
SET NOCOUNT ON;
-- Manager dashboard. @Days = period length (30 / 90 / 365), @Branch = branch name or 'All branches'
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @d int = CASE WHEN ISNULL(@Days, 0) <= 0 THEN 30 ELSE @Days END;
DECLARE @from datetimeoffset = DATEADD(DAY, -@d, @now);
DECLARE @br nvarchar(150) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Branch, N''))), N''), N'All branches');
;WITH b AS (
  -- live bookings: revenue = payments actually collected
  SELECT r.ReservationNumber AS Num, r.VehicleId, r.PickupBranchId AS BranchId, r.StartDate, r.EndDate, r.CreatedAt, r.Status, r.TotalPrice,
         ISNULL(pay.Paid, 0) AS Revenue
  FROM rntldf.Reservations r
  OUTER APPLY (SELECT SUM(p.Amount) AS Paid FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid') pay
  UNION ALL
  -- earlier bookings (archive): completed ones were paid in full, cancelled ones were refunded
  SELECT a.ReservationNumber, a.VehicleId, a.BranchId, a.StartDate, a.EndDate, a.CreatedAt, a.Status, a.TotalPrice,
         CASE WHEN a.Status = N'Completed' THEN a.TotalPrice ELSE 0 END
  FROM rntldf.ReservationArchive a
), f AS (
  SELECT b.*, br.Name AS BranchName FROM b JOIN rntldf.Branches br ON br.Id = b.BranchId
  WHERE @br IS NULL OR br.Name = @br
), cur AS (SELECT * FROM f WHERE StartDate >= @from AND StartDate < @now)
, s AS (
  SELECT CASE Status WHEN N'Completed' THEN N'Completed' WHEN N'Cancelled' THEN N'Cancelled' WHEN N'Active' THEN N'Picked up'
                     WHEN N'Confirmed' THEN N'Confirmed' WHEN N'Returned' THEN N'Returned' WHEN N'Pending' THEN N'Waiting' ELSE Status END AS Label
  FROM cur
)
SELECT Label, COUNT(*) AS Value,
       CASE Label WHEN N'Completed' THEN N'#A7823B' WHEN N'Cancelled' THEN N'#8A8A90' WHEN N'Picked up' THEN N'#3B6EA7'
                  WHEN N'Confirmed' THEN N'#2E7D5B' WHEN N'Returned' THEN N'#7A5BA7' ELSE N'#D9A441' END AS Color
FROM s GROUP BY Label ORDER BY COUNT(*) DESC;


-- ============================================================
-- 4. Revenue by branch
-- ============================================================
SET NOCOUNT ON;
-- Manager dashboard. @Days = period length (30 / 90 / 365), @Branch = branch name or 'All branches'
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @d int = CASE WHEN ISNULL(@Days, 0) <= 0 THEN 30 ELSE @Days END;
DECLARE @from datetimeoffset = DATEADD(DAY, -@d, @now);
DECLARE @br nvarchar(150) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Branch, N''))), N''), N'All branches');
;WITH b AS (
  -- live bookings: revenue = payments actually collected
  SELECT r.ReservationNumber AS Num, r.VehicleId, r.PickupBranchId AS BranchId, r.StartDate, r.EndDate, r.CreatedAt, r.Status, r.TotalPrice,
         ISNULL(pay.Paid, 0) AS Revenue
  FROM rntldf.Reservations r
  OUTER APPLY (SELECT SUM(p.Amount) AS Paid FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid') pay
  UNION ALL
  -- earlier bookings (archive): completed ones were paid in full, cancelled ones were refunded
  SELECT a.ReservationNumber, a.VehicleId, a.BranchId, a.StartDate, a.EndDate, a.CreatedAt, a.Status, a.TotalPrice,
         CASE WHEN a.Status = N'Completed' THEN a.TotalPrice ELSE 0 END
  FROM rntldf.ReservationArchive a
), f AS (
  SELECT b.*, br.Name AS BranchName FROM b JOIN rntldf.Branches br ON br.Id = b.BranchId
  WHERE @br IS NULL OR br.Name = @br
), cur AS (SELECT * FROM f WHERE StartDate >= @from AND StartDate < @now)
SELECT CASE br.Name WHEN N'Istanbul Airport' THEN N'IST Airport' WHEN N'Sabiha Gökçen Airport' THEN N'SAW Airport' WHEN N'Istanbul City Centre' THEN N'City Centre' WHEN N'Kadıköy Bağdat Avenue' THEN N'Kadıköy' WHEN N'Nişantaşı Boutique' THEN N'Nişantaşı' WHEN N'Lamborghini Centre Istanbul' THEN N'Lamborghini Ctr' WHEN N'Porsche Centre Istanbul' THEN N'Porsche Ctr' ELSE br.Name END AS Label,
       CAST(ISNULL(SUM(cur.Revenue), 0) AS int) AS Revenue,
       COUNT(cur.Num) AS Bookings,
       N'#A7823B' AS Color
FROM rntldf.Branches br
LEFT JOIN cur ON cur.BranchId = br.Id
WHERE br.IsActive = 1 AND (@br IS NULL OR br.Name = @br)
GROUP BY br.Name
ORDER BY SUM(cur.Revenue) DESC;


-- ============================================================
-- 5. Most booked models
-- ============================================================
SET NOCOUNT ON;
-- Manager dashboard. @Days = period length (30 / 90 / 365), @Branch = branch name or 'All branches'
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @d int = CASE WHEN ISNULL(@Days, 0) <= 0 THEN 30 ELSE @Days END;
DECLARE @from datetimeoffset = DATEADD(DAY, -@d, @now);
DECLARE @br nvarchar(150) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Branch, N''))), N''), N'All branches');
;WITH b AS (
  -- live bookings: revenue = payments actually collected
  SELECT r.ReservationNumber AS Num, r.VehicleId, r.PickupBranchId AS BranchId, r.StartDate, r.EndDate, r.CreatedAt, r.Status, r.TotalPrice,
         ISNULL(pay.Paid, 0) AS Revenue
  FROM rntldf.Reservations r
  OUTER APPLY (SELECT SUM(p.Amount) AS Paid FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid') pay
  UNION ALL
  -- earlier bookings (archive): completed ones were paid in full, cancelled ones were refunded
  SELECT a.ReservationNumber, a.VehicleId, a.BranchId, a.StartDate, a.EndDate, a.CreatedAt, a.Status, a.TotalPrice,
         CASE WHEN a.Status = N'Completed' THEN a.TotalPrice ELSE 0 END
  FROM rntldf.ReservationArchive a
), f AS (
  SELECT b.*, br.Name AS BranchName FROM b JOIN rntldf.Branches br ON br.Id = b.BranchId
  WHERE @br IS NULL OR br.Name = @br
), cur AS (SELECT * FROM f WHERE StartDate >= @from AND StartDate < @now)
SELECT TOP 5 CONCAT(m.Brand, N' ', m.Model) AS Label,
       COUNT(*) AS Bookings,
       CAST(SUM(cur.Revenue) AS int) AS Revenue,
       N'#0B0B0D' AS Color
FROM cur
JOIN rntldf.Vehicles v ON v.Id = cur.VehicleId
JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
WHERE cur.Status <> N'Cancelled'
GROUP BY m.Brand, m.Model
ORDER BY COUNT(*) DESC, SUM(cur.Revenue) DESC;


-- ============================================================
-- 6. Bookings by category
-- ============================================================
SET NOCOUNT ON;
-- Manager dashboard. @Days = period length (30 / 90 / 365), @Branch = branch name or 'All branches'
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @d int = CASE WHEN ISNULL(@Days, 0) <= 0 THEN 30 ELSE @Days END;
DECLARE @from datetimeoffset = DATEADD(DAY, -@d, @now);
DECLARE @br nvarchar(150) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Branch, N''))), N''), N'All branches');
;WITH b AS (
  -- live bookings: revenue = payments actually collected
  SELECT r.ReservationNumber AS Num, r.VehicleId, r.PickupBranchId AS BranchId, r.StartDate, r.EndDate, r.CreatedAt, r.Status, r.TotalPrice,
         ISNULL(pay.Paid, 0) AS Revenue
  FROM rntldf.Reservations r
  OUTER APPLY (SELECT SUM(p.Amount) AS Paid FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid') pay
  UNION ALL
  -- earlier bookings (archive): completed ones were paid in full, cancelled ones were refunded
  SELECT a.ReservationNumber, a.VehicleId, a.BranchId, a.StartDate, a.EndDate, a.CreatedAt, a.Status, a.TotalPrice,
         CASE WHEN a.Status = N'Completed' THEN a.TotalPrice ELSE 0 END
  FROM rntldf.ReservationArchive a
), f AS (
  SELECT b.*, br.Name AS BranchName FROM b JOIN rntldf.Branches br ON br.Id = b.BranchId
  WHERE @br IS NULL OR br.Name = @br
), cur AS (SELECT * FROM f WHERE StartDate >= @from AND StartDate < @now)
SELECT c.Name AS Label, COUNT(*) AS Value,
       CHOOSE(ROW_NUMBER() OVER (ORDER BY COUNT(*) DESC), N'#A7823B', N'#0B0B0D', N'#6E1A1A', N'#C9A86A', N'#4A4A4F', N'#8C6A2F', N'#B5B5BA', N'#2A0B0B', N'#D9C9A3') AS Color
FROM cur
JOIN rntldf.Vehicles v ON v.Id = cur.VehicleId
JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
JOIN rntldf.VehicleCategories c ON c.Id = m.CategoryId
WHERE cur.Status <> N'Cancelled'
GROUP BY c.Name
ORDER BY COUNT(*) DESC;


-- ============================================================
-- 7. Fleet utilisation by branch
-- ============================================================
SET NOCOUNT ON;
-- Manager dashboard. @Days = period length (30 / 90 / 365), @Branch = branch name or 'All branches'
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @d int = CASE WHEN ISNULL(@Days, 0) <= 0 THEN 30 ELSE @Days END;
DECLARE @from datetimeoffset = DATEADD(DAY, -@d, @now);
DECLARE @br nvarchar(150) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Branch, N''))), N''), N'All branches');
;WITH b AS (
  -- live bookings: revenue = payments actually collected
  SELECT r.ReservationNumber AS Num, r.VehicleId, r.PickupBranchId AS BranchId, r.StartDate, r.EndDate, r.CreatedAt, r.Status, r.TotalPrice,
         ISNULL(pay.Paid, 0) AS Revenue
  FROM rntldf.Reservations r
  OUTER APPLY (SELECT SUM(p.Amount) AS Paid FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid') pay
  UNION ALL
  -- earlier bookings (archive): completed ones were paid in full, cancelled ones were refunded
  SELECT a.ReservationNumber, a.VehicleId, a.BranchId, a.StartDate, a.EndDate, a.CreatedAt, a.Status, a.TotalPrice,
         CASE WHEN a.Status = N'Completed' THEN a.TotalPrice ELSE 0 END
  FROM rntldf.ReservationArchive a
), f AS (
  SELECT b.*, br.Name AS BranchName FROM b JOIN rntldf.Branches br ON br.Id = b.BranchId
  WHERE @br IS NULL OR br.Name = @br
), u AS (
  SELECT BranchId, SUM(DATEDIFF(MINUTE, CASE WHEN StartDate > @from THEN StartDate ELSE @from END, CASE WHEN EndDate < @now THEN EndDate ELSE @now END) / 1440.0) AS CarDays
  FROM f WHERE Status <> N'Cancelled' AND EndDate > @from AND StartDate < @now
  GROUP BY BranchId
), fl AS (SELECT BranchId, COUNT(*) AS Cars FROM rntldf.Vehicles WHERE IsActive = 1 GROUP BY BranchId)
SELECT br.Name AS BranchName, fl.Cars,
       CAST(ROUND(ISNULL(u.CarDays, 0) * 100.0 / NULLIF(fl.Cars * @d, 0), 0) AS int) AS Pct,
       CONCAT(CAST(ROUND(ISNULL(u.CarDays, 0) * 100.0 / NULLIF(fl.Cars * @d, 0), 0) AS int), N'%  ·  ', fl.Cars, N' cars') AS Label
FROM rntldf.Branches br
JOIN fl ON fl.BranchId = br.Id
LEFT JOIN u ON u.BranchId = br.Id
WHERE br.IsActive = 1 AND (@br IS NULL OR br.Name = @br)
ORDER BY 3 DESC;


-- ============================================================
-- 8. Items that need action
-- ============================================================
SET NOCOUNT ON;
-- Manager dashboard. @Days = period length (30 / 90 / 365), @Branch = branch name or 'All branches'
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @d int = CASE WHEN ISNULL(@Days, 0) <= 0 THEN 30 ELSE @Days END;
DECLARE @from datetimeoffset = DATEADD(DAY, -@d, @now);
DECLARE @br nvarchar(150) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Branch, N''))), N''), N'All branches');
;WITH r AS (
  SELECT r.*, CASE WHEN EXISTS (SELECT 1 FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid' AND LEFT(p.PaymentMethod, 15) = N'Booking deposit') THEN 1 ELSE 0 END AS DepositPaid
  FROM rntldf.Reservations r JOIN rntldf.Branches br ON br.Id = r.PickupBranchId
  WHERE @br IS NULL OR br.Name = @br
), x AS (
  SELECT 1 AS SortNo, N'Overdue returns' AS Title, N'Cars past their agreed return time' AS Detail, (SELECT COUNT(*) FROM r WHERE Status = N'Active' AND EndDate < @now) AS Cnt, N'#B3261E' AS Hot
  UNION ALL SELECT 2, N'Final bills to collect', N'Returned cars with the balance still unpaid', (SELECT COUNT(*) FROM r WHERE Status = N'Returned'), N'#B3261E'
  UNION ALL SELECT 3, N'Waiting for confirmation', N'Deposit paid, staff decision needed', (SELECT COUNT(*) FROM r WHERE Status = N'Pending' AND DepositPaid = 1), N'#D9A441'
  UNION ALL SELECT 4, N'Pickups due', N'Confirmed bookings due today or earlier, car not collected yet', (SELECT COUNT(*) FROM r WHERE Status = N'Confirmed' AND CAST(StartDate AS date) <= CAST(@now AS date)), N'#2E7D5B'
  UNION ALL SELECT 5, N'Returns due today', N'Cars on the road that come back today', (SELECT COUNT(*) FROM r WHERE Status = N'Active' AND CAST(EndDate AS date) = CAST(@now AS date)), N'#3B6EA7'
)
SELECT Title, Detail, CAST(Cnt AS nvarchar(10)) AS CountText, Cnt,
       CASE WHEN Cnt = 0 THEN N'#B5B5BA' ELSE Hot END AS Color,
       CASE WHEN Cnt = 0 THEN N'All clear' ELSE N'Needs action' END AS StateText
FROM x ORDER BY SortNo;


-- ============================================================
-- 9. Latest bookings
-- ============================================================
SET NOCOUNT ON;
-- Manager dashboard. @Days = period length (30 / 90 / 365), @Branch = branch name or 'All branches'
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @d int = CASE WHEN ISNULL(@Days, 0) <= 0 THEN 30 ELSE @Days END;
DECLARE @from datetimeoffset = DATEADD(DAY, -@d, @now);
DECLARE @br nvarchar(150) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Branch, N''))), N''), N'All branches');
;WITH b AS (
  -- live bookings: revenue = payments actually collected
  SELECT r.ReservationNumber AS Num, r.VehicleId, r.PickupBranchId AS BranchId, r.StartDate, r.EndDate, r.CreatedAt, r.Status, r.TotalPrice,
         ISNULL(pay.Paid, 0) AS Revenue
  FROM rntldf.Reservations r
  OUTER APPLY (SELECT SUM(p.Amount) AS Paid FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid') pay
  UNION ALL
  -- earlier bookings (archive): completed ones were paid in full, cancelled ones were refunded
  SELECT a.ReservationNumber, a.VehicleId, a.BranchId, a.StartDate, a.EndDate, a.CreatedAt, a.Status, a.TotalPrice,
         CASE WHEN a.Status = N'Completed' THEN a.TotalPrice ELSE 0 END
  FROM rntldf.ReservationArchive a
), f AS (
  SELECT b.*, br.Name AS BranchName FROM b JOIN rntldf.Branches br ON br.Id = b.BranchId
  WHERE @br IS NULL OR br.Name = @br
), cur AS (SELECT * FROM f WHERE StartDate >= @from AND StartDate < @now)
SELECT TOP 8 f.Num AS BookingNo,
       CONCAT(m.Brand, N' ', m.Model) AS CarName,
       f.BranchName,
       CONCAT(FORMAT(f.StartDate, 'd MMM', 'en-US'), N' → ', FORMAT(f.EndDate, 'd MMM', 'en-US')) AS DatesText,
       CASE f.Status WHEN N'Active' THEN N'Picked up' WHEN N'Pending' THEN N'Waiting' ELSE f.Status END AS StatusText,
       CONCAT(N'€', FORMAT(f.TotalPrice, 'N0', 'en-US')) AS AmountText,
       FORMAT(f.CreatedAt, 'd MMM, HH:mm', 'en-US') AS BookedText
FROM f
JOIN rntldf.Vehicles v ON v.Id = f.VehicleId
JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
WHERE f.CreatedAt < @now
ORDER BY f.CreatedAt DESC;


-- ============================================================
-- 10. Branch filter
-- ============================================================
SELECT Label FROM (SELECT N'All branches' AS Label, 0 AS SortNo UNION ALL SELECT Name, 1 FROM rntldf.Branches WHERE IsActive = 1) x ORDER BY SortNo, Label;


-- ============================================================
-- 11. Support figures
-- ============================================================
DECLARE @w int = (SELECT COUNT(*) FROM rntldf.SupportQuestions WHERE Answer IS NULL);
DECLARE @a int = (SELECT COUNT(*) FROM rntldf.SupportQuestions WHERE Answer IS NOT NULL);
DECLARE @rc int = (SELECT COUNT(*) FROM rntldf.Reviews WHERE IsVisible = 1);
DECLARE @avg decimal(4,2) = (SELECT AVG(CAST(Rating AS decimal(4,2))) FROM rntldf.Reviews WHERE IsVisible = 1);
DECLARE @old nvarchar(60) = (SELECT TOP 1 FORMAT(AskedAt, 'dd MMM yyyy', 'en-US') FROM rntldf.SupportQuestions WHERE Answer IS NULL ORDER BY AskedAt);
SELECT CAST(@w AS nvarchar(10)) AS WaitingText, CAST(@a AS nvarchar(10)) AS AnsweredText,
  CAST(@rc AS nvarchar(10)) AS ReviewCountText, FORMAT(ISNULL(@avg, 0), '0.0', 'en-US') AS AvgText,
  CASE WHEN @w = 0 THEN N'All questions answered' ELSE CONCAT(N'oldest from ', @old) END AS WaitingSub,
  CASE WHEN @w > 0 THEN 1 ELSE 0 END AS HasWaiting
WHERE EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager');


-- ============================================================
-- 12. Alert for a new question or review
-- ============================================================
SET NOCOUNT ON;
DECLARE @isMgr bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager') THEN 1 ELSE 0 END;
DECLARE @t TABLE (Kind nvarchar(20), CreatedAt datetimeoffset, Name nvarchar(200), Email nvarchar(200), Account nvarchar(200), Headline nvarchar(300), Body nvarchar(2000));
IF @isMgr = 1
BEGIN
  INSERT INTO @t SELECT N'QUESTION', AskedAt, AskerName, AskerEmail, Username, Subject, Question FROM rntldf.SupportQuestions WHERE ManagerSeenAt IS NULL;
  INSERT INTO @t SELECT N'REVIEW', CreatedAt, ReviewerName, NULL, Username, CONCAT(REPLICATE(NCHAR(9733), Rating), REPLICATE(NCHAR(9734), 5 - Rating), N'  ', Rating, N'/5'), Comment FROM rntldf.Reviews WHERE ManagerSeenAt IS NULL;
END
DECLARE @cnt int = (SELECT COUNT(*) FROM @t);
SELECT TOP 1
  @cnt AS NewCount,
  CAST(1 AS bit) AS HasNew,
  CASE WHEN t.Kind = N'QUESTION' THEN NCHAR(55357)+NCHAR(56596)+N'  NEW QUESTION FROM A CUSTOMER' ELSE NCHAR(55357)+NCHAR(56596)+N'  NEW REVIEW FROM A CUSTOMER' END AS KindText,
  ISNULL(NULLIF(LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))), N''), t.Name) AS CustomerName,
  CONCAT(N'Email: ', ISNULL(t.Email, ISNULL(u.UserName, N'not given')),
         N'   ·   Phone: ', ISNULL(NULLIF(p.PhoneNumber, N''), N'not given'),
         N'   ·   ', CASE WHEN t.Account IS NULL THEN N'Guest (no account)' ELSE CONCAT(N'Account: ', t.Account) END,
         CASE WHEN NULLIF(p.City, N'') IS NULL THEN N'' ELSE CONCAT(N'   ·   City: ', p.City) END) AS ContactText,
  CONCAT(CASE WHEN t.Kind = N'QUESTION' THEN NCHAR(55357)+NCHAR(56596)+N' New question from ' ELSE NCHAR(55357)+NCHAR(56596)+N' New review from ' END,
    ISNULL(NULLIF(LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))), N''), t.Name),
    N'  |  ', ISNULL(t.Email, ISNULL(u.UserName, N'no email')),
    N'  |  Phone: ', ISNULL(NULLIF(p.PhoneNumber, N''), N'not given'),
    N'  |  ', CASE WHEN t.Account IS NULL THEN N'Guest' ELSE N'Registered customer' END,
    N'  |  ', t.Headline, N': ', LEFT(t.Body, 120), CASE WHEN LEN(t.Body) > 120 THEN N'…' ELSE N'' END,
    CASE WHEN @cnt > 1 THEN CONCAT(N'  (+', @cnt - 1, N' more in Support inbox)') ELSE N'' END) AS ToastText,
  t.Headline AS HeadlineText,
  t.Body AS BodyText,
  CONCAT(N'Sent ', FORMAT(DATEADD(HOUR, 3, CAST(t.CreatedAt AS datetime2)), 'd MMM yyyy, HH:mm'),
         CASE WHEN @cnt > 1 THEN CONCAT(N'   ·   + ', @cnt - 1, N' more new message(s) in the Support inbox') ELSE N'' END) AS FooterText
FROM @t t
LEFT JOIN dbo.KUser u ON t.Account IS NOT NULL AND u.UserName = t.Account
LEFT JOIN rntldf.CustomerProfiles p ON p.UserId = u.Id
ORDER BY t.CreatedAt DESC;


-- ============================================================
-- 13. Mark alerts as seen
-- ============================================================
IF EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
BEGIN
  UPDATE rntldf.SupportQuestions SET ManagerSeenAt = SYSDATETIMEOFFSET() WHERE ManagerSeenAt IS NULL;
  UPDATE rntldf.Reviews SET ManagerSeenAt = SYSDATETIMEOFFSET() WHERE ManagerSeenAt IS NULL;
END
SELECT CAST(1 AS bit) AS Success;
