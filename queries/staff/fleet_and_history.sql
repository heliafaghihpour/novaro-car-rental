-- NOVARO Car Rental | Fleet availability and rental history
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Availability by branch
-- ============================================================
SET NOCOUNT ON;
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @isStaff bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1) THEN 1 ELSE 0 END;
WITH car AS (
  SELECT v.Id, v.BranchId, v.CategoryId,
    CASE WHEN v.IsActive = 0 OR ISNULL(v.Status, N'Available') <> N'Available' THEN 1 ELSE 0 END AS IsOff,
    CASE WHEN EXISTS (SELECT 1 FROM rntldf.Reservations r WHERE r.VehicleId = v.Id AND r.Status = N'Active') THEN 1 ELSE 0 END AS IsOut,
    CASE WHEN EXISTS (SELECT 1 FROM rntldf.Reservations r WHERE r.VehicleId = v.Id AND r.Status IN (N'Pending', N'Confirmed') AND r.EndDate >= @now) THEN 1 ELSE 0 END AS IsBooked
  FROM rntldf.Vehicles v
), agg AS (
  SELECT b.Id AS BranchId, b.Name AS BranchName, ISNULL(b.City, N'') AS City,
    COUNT(c.Id) AS Total,
    ISNULL(SUM(CASE WHEN c.IsOff = 0 AND c.IsOut = 0 THEN 1 ELSE 0 END), 0) AS AvailableNow,
    ISNULL(SUM(c.IsOut), 0) AS OutNow,
    ISNULL(SUM(c.IsBooked), 0) AS Booked,
    ISNULL(SUM(c.IsOff), 0) AS OffFleet
  FROM rntldf.Branches b
  LEFT JOIN car c ON c.BranchId = b.Id
  WHERE b.IsActive = 1
  GROUP BY b.Id, b.Name, b.City
)
SELECT CAST(a.BranchId AS nvarchar(36)) AS BranchId,
  a.BranchName,
  CONCAT(a.BranchName, CASE WHEN a.City = N'' THEN N'' ELSE N' · ' + a.City END) AS BranchCell,
  a.Total, a.AvailableNow, a.OutNow, a.Booked, a.OffFleet,
  CONCAT(a.Total, N' cars') AS TotalText,
  CONCAT(a.AvailableNow, N' available now') AS AvailableText,
  CONCAT(a.OutNow, N' out · ', a.Booked, N' booked', CASE WHEN a.OffFleet > 0 THEN CONCAT(N' · ', a.OffFleet, N' off fleet') ELSE N'' END) AS UsageText,
  CASE WHEN a.Total = 0 THEN 0 ELSE CAST(ROUND(100.0 * a.AvailableNow / a.Total, 0) AS int) END AS AvailablePct,
  CONCAT(REPLICATE(NCHAR(9608), CASE WHEN a.Total = 0 THEN 0 ELSE CAST(ROUND(10.0 * a.AvailableNow / a.Total, 0) AS int) END),
         REPLICATE(NCHAR(9617), 10 - CASE WHEN a.Total = 0 THEN 0 ELSE CAST(ROUND(10.0 * a.AvailableNow / a.Total, 0) AS int) END),
         N'  ', CASE WHEN a.Total = 0 THEN 0 ELSE CAST(ROUND(100.0 * a.AvailableNow / a.Total, 0) AS int) END, NCHAR(37)) AS AvailabilityBar,
  ISNULL((SELECT STRING_AGG(CONCAT(cat.Name, N' ', x.Av, N'/', x.Tot), N'  ·  ') WITHIN GROUP (ORDER BY cat.Name)
          FROM (SELECT c.CategoryId, COUNT(*) AS Tot, SUM(CASE WHEN c.IsOff = 0 AND c.IsOut = 0 THEN 1 ELSE 0 END) AS Av
                FROM car c WHERE c.BranchId = a.BranchId GROUP BY c.CategoryId) x
          JOIN rntldf.VehicleCategories cat ON cat.Id = x.CategoryId), N'No cars') AS CategoryBreakdown
FROM agg a
WHERE @isStaff = 1
ORDER BY a.BranchName


-- ============================================================
-- 2. Availability of each car
-- ============================================================
SET NOCOUNT ON;
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @isStaff bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1) THEN 1 ELSE 0 END;
DECLARE @br nvarchar(36) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@BranchId, N''))), N''), N'ANY');
DECLARE @q nvarchar(100) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Search, N''))), N''), N'*');
SELECT CAST(v.Id AS nvarchar(36)) AS VehicleId,
  b.Name AS BranchName,
  ISNULL(cat.Name, N'Other') AS CategoryName,
  CONCAT(b.Name, N' · ', ISNULL(cat.Name, N'Other')) AS BranchCategoryCell,
  CONCAT(UPPER(v.Brand), N' ', v.Model, N' · ', v.PlateNumber, CASE WHEN ISNULL(v.Color, N'') = N'' THEN N'' ELSE N' · ' + v.Color END) AS CarCell,
  CASE WHEN v.IsActive = 0 OR ISNULL(v.Status, N'Available') <> N'Available' THEN CONCAT(NCHAR(9679), N' Off fleet (', ISNULL(v.Status, N'inactive'), N')')
       WHEN rel.Status = N'Active' THEN CONCAT(NCHAR(9679), N' Out now · due back ', FORMAT(rel.EndDate, 'd MMM HH:mm'))
       WHEN rel.Status IN (N'Pending', N'Confirmed') AND rel.StartDate <= @now THEN CONCAT(NCHAR(9679), N' Pickup due now')
       WHEN rel.Status IN (N'Pending', N'Confirmed') THEN CONCAT(NCHAR(9679), N' Available · booked from ', FORMAT(rel.StartDate, 'd MMM'))
       ELSE CONCAT(NCHAR(9679), N' Available') END AS StatusText,
  CASE WHEN v.IsActive = 0 OR ISNULL(v.Status, N'Available') <> N'Available' THEN N'Off fleet'
       WHEN rel.Status = N'Active' THEN N'Out'
       WHEN rel.Status IN (N'Pending', N'Confirmed') THEN N'Booked'
       ELSE N'Available' END AS StatusKey,
  CASE WHEN rel.Id IS NULL THEN N'No open booking'
       ELSE CONCAT(rel.ReservationNumber, N' · ', LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))), N' · ',
                   CASE rel.Status WHEN N'Pending' THEN N'waiting for confirmation' WHEN N'Confirmed' THEN N'confirmed'
                        WHEN N'Active' THEN N'on rent' WHEN N'Returned' THEN N'returned' ELSE LOWER(rel.Status) END) END AS BookingCell,
  CASE WHEN rel.Id IS NULL THEN N'—'
       WHEN rel.Status = N'Returned' THEN CONCAT(NCHAR(55357), NCHAR(57312), N' Final bill due · ', NCHAR(8364), FORMAT(pay.PendingFinal, 'N0'))
       WHEN pay.DepositPaid = 1 AND rel.Status IN (N'Active', N'Confirmed') THEN CONCAT(NCHAR(55357), NCHAR(57314), N' Deposit paid · ', NCHAR(8364), FORMAT(pay.PendingFinal, 'N0'), N' due at return')
       WHEN pay.DepositPaid = 1 THEN CONCAT(NCHAR(55357), NCHAR(57314), N' Deposit paid · awaiting confirmation')
       ELSE CONCAT(NCHAR(55357), NCHAR(56628), N' Deposit NOT paid') END AS PaymentText,
  CAST(CASE WHEN rel.Id IS NOT NULL AND (pay.DepositPaid = 0 OR rel.Status = N'Returned') THEN 1 ELSE 0 END AS bit) AS PaymentAttention
FROM rntldf.Vehicles v
JOIN rntldf.Branches b ON b.Id = v.BranchId
LEFT JOIN rntldf.VehicleCategories cat ON cat.Id = v.CategoryId
OUTER APPLY (
  SELECT TOP 1 r.Id, r.ReservationNumber, r.Status, r.StartDate, r.EndDate, r.CustomerProfileId
  FROM rntldf.Reservations r
  WHERE r.VehicleId = v.Id AND (r.Status IN (N'Active', N'Returned') OR (r.Status IN (N'Pending', N'Confirmed') AND r.EndDate >= @now))
  ORDER BY CASE r.Status WHEN N'Active' THEN 0 WHEN N'Returned' THEN 1 ELSE 2 END, r.StartDate
) rel
LEFT JOIN rntldf.CustomerProfiles cp ON cp.Id = rel.CustomerProfileId
LEFT JOIN dbo.KUser u ON u.Id = cp.UserId
OUTER APPLY (
  SELECT CAST(CASE WHEN EXISTS (SELECT 1 FROM rntldf.Payments p WHERE p.ReservationId = rel.Id AND p.PaymentMethod LIKE N'Booking deposit%' AND p.Status = N'Paid') THEN 1 ELSE 0 END AS bit) AS DepositPaid,
         ISNULL((SELECT SUM(p.Amount) FROM rntldf.Payments p WHERE p.ReservationId = rel.Id AND p.Status = N'Pending' AND p.PaymentMethod IN (N'Balance at return', N'Extra charges')), 0) AS PendingFinal
) pay
WHERE @isStaff = 1
  AND (@br IS NULL OR CAST(v.BranchId AS nvarchar(36)) = @br)
  AND (@q IS NULL OR v.Brand LIKE N'%' + @q + N'%' OR v.Model LIKE N'%' + @q + N'%' OR v.PlateNumber LIKE N'%' + @q + N'%'
       OR cat.Name LIKE N'%' + @q + N'%' OR b.Name LIKE N'%' + @q + N'%' OR rel.ReservationNumber LIKE N'%' + @q + N'%')
ORDER BY b.Name, cat.Name, CASE WHEN rel.Id IS NULL THEN 1 ELSE 0 END, v.Brand, v.Model, v.PlateNumber


-- ============================================================
-- 3. Rental history
-- ============================================================
SET NOCOUNT ON;
-- Türkiye wall-clock time, the same convention the booking dates are saved in
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @today date = CAST(@now AS date);
DECLARE @isStaff bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1) THEN 1 ELSE 0 END;
DECLARE @br nvarchar(36) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@BranchId, N''))), N''), N'ANY');
DECLARE @q nvarchar(100) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Search, N''))), N''), N'*');
SELECT TOP 300
  CAST(r.Id AS nvarchar(36)) AS ReservationId,
  r.ReservationNumber,
  LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))) AS CustomerName,
  u.Username AS CustomerEmail,
  ISNULL(cp.PhoneNumber, N'') AS CustomerPhone,
  ISNULL(cp.LicenseNumber, N'') AS LicenseNumber,
  CONCAT(m.Brand, N' ', m.Model) AS CarName,
  v.PlateNumber,
  ISNULL(b.Name, N'') AS BranchName,
  CONCAT(FORMAT(r.StartDate, 'd MMM yyyy HH:mm'), N' → ', FORMAT(r.EndDate, 'd MMM yyyy HH:mm')) AS PlannedText,
  ISNULL(FORMAT(r.PickedUpAt, 'd MMM yyyy HH:mm'), N'—') AS PickedUpText,
  ISNULL(FORMAT(ISNULL(rr.ActualReturnAt, r.ReturnedAt), 'd MMM yyyy HH:mm'), N'—') AS ReturnedText,
  CASE WHEN ISNULL(rr.LateMinutes, 0) = 0 THEN N'On time'
       ELSE CONCAT(CASE WHEN rr.LateMinutes >= 1440 THEN CONCAT(rr.LateMinutes / 1440, N' d ') ELSE N'' END, (rr.LateMinutes % 1440) / 60, N' h ', rr.LateMinutes % 60, N' min late') END AS LateText,
  -- full return report: late return, penalties, damage, staff notes, extra total
  CONCAT_WS(N' · ',
    CASE WHEN rr.ReservationId IS NULL THEN NULL WHEN ISNULL(rr.LateFee, 0) > 0 THEN CONCAT(N'Late return €', FORMAT(rr.LateFee, 'N0')) ELSE N'Returned on time' END,
    CASE WHEN rr.PenaltyFee > 0 OR NULLIF(rr.PenaltyDescription, N'') IS NOT NULL THEN CONCAT(N'Penalty: ', ISNULL(NULLIF(rr.PenaltyDescription, N''), N'-'), N' €', FORMAT(rr.PenaltyFee, 'N0')) END,
    CASE WHEN rr.HadDamage = 1 OR rr.DamageFee > 0 THEN CONCAT(N'Damage: ', ISNULL(NULLIF(rr.DamageDescription, N''), N'-'), N' €', FORMAT(rr.DamageFee, 'N0')) END,
    CASE WHEN NULLIF(rr.StaffNotes, N'') IS NOT NULL THEN CONCAT(N'Notes: ', rr.StaffNotes) END,
    CASE WHEN rr.ReservationId IS NOT NULL THEN CONCAT(N'Extra costs total €', FORMAT(rr.ExtraTotal, 'N0')) END) AS IssuesText,
  CONCAT(N'€', FORMAT(ISNULL(rr.ExtraTotal, 0), 'N0')) AS ExtraText,
  CONCAT(N'€', FORMAT(r.TotalPrice + ISNULL(rr.ExtraTotal, 0), 'N0')) AS TotalChargedText,
  CASE WHEN r.Status = N'Completed' THEN N'Paid in full' ELSE CONCAT(N'Awaiting payment · €', FORMAT(due.Amount, 'N0')) END AS PaymentLabel,
  r.Status
FROM rntldf.Reservations r
JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
JOIN dbo.KUser u ON u.Id = cp.UserId
JOIN rntldf.Vehicles v ON v.Id = r.VehicleId
JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
LEFT JOIN rntldf.VehicleModelColors c ON c.Id = v.ColorId
LEFT JOIN rntldf.Branches b ON b.Id = r.PickupBranchId
LEFT JOIN rntldf.ReturnReports rr ON rr.ReservationId = r.Id
OUTER APPLY (SELECT ISNULL(SUM(Amount), 0) AS Amount FROM rntldf.Payments
             WHERE ReservationId = r.Id AND Status = N'Pending'
               AND PaymentMethod IN (N'Balance at return', N'Extra charges')) due
WHERE @isStaff = 1 AND r.Status IN (N'Returned', N'Completed')
  AND (@br IS NULL OR CAST(r.PickupBranchId AS nvarchar(36)) = @br)
  AND (@q IS NULL OR r.ReservationNumber LIKE N'%' + @q + N'%' OR CONCAT(u.FirstName, N' ', u.LastName) LIKE N'%' + @q + N'%'
       OR u.Username LIKE N'%' + @q + N'%' OR v.PlateNumber LIKE N'%' + @q + N'%' OR CONCAT(m.Brand, N' ', m.Model) LIKE N'%' + @q + N'%')
ORDER BY ISNULL(rr.ActualReturnAt, r.ReturnedAt) DESC
