-- NOVARO Car Rental | Returns: inspect the car and send the final bill
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Save a return and create the final bill
-- ============================================================
SET NOCOUNT ON;
SET XACT_ABORT ON;  -- any error undoes the whole step
-- Türkiye wall-clock time, the same convention the booking dates are saved in
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @today date = CAST(@now AS date);
DECLARE @isStaff bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1) THEN 1 ELSE 0 END;
DECLARE @rid uniqueidentifier = TRY_CAST(@ReservationId AS uniqueidentifier);
DECLARE @lateS nvarchar(30) = REPLACE(LTRIM(RTRIM(ISNULL(@LateFee, N''))), N',', N'.');
DECLARE @penS  nvarchar(30) = REPLACE(LTRIM(RTRIM(ISNULL(@PenaltyFee, N''))), N',', N'.');
DECLARE @dmgS  nvarchar(30) = REPLACE(LTRIM(RTRIM(ISNULL(@DamageFee, N''))), N',', N'.');
DECLARE @late decimal(18,2) = CASE WHEN @lateS = N'' THEN 0 ELSE TRY_CAST(@lateS AS decimal(18,2)) END;
DECLARE @pen  decimal(18,2) = CASE WHEN @penS  = N'' THEN 0 ELSE TRY_CAST(@penS  AS decimal(18,2)) END;
DECLARE @dmg  decimal(18,2) = CASE WHEN @dmgS  = N'' THEN 0 ELSE TRY_CAST(@dmgS  AS decimal(18,2)) END;
DECLARE @penDesc nvarchar(500)  = NULLIF(LTRIM(RTRIM(ISNULL(@PenaltyDescription, N''))), N'');
DECLARE @dmgDesc nvarchar(1000) = NULLIF(LTRIM(RTRIM(ISNULL(@DamageDescription, N''))), N'');
DECLARE @notes   nvarchar(1000) = NULLIF(LTRIM(RTRIM(ISNULL(@StaffNotes, N''))), N'');
DECLARE @hadDmg bit = CASE WHEN LOWER(ISNULL(@HadDamage, N'')) IN (N'1', N'true', N'yes') OR ISNULL(@dmg, 0) > 0 OR @dmgDesc IS NOT NULL THEN 1 ELSE 0 END;
DECLARE @km int = TRY_CAST(NULLIF(LTRIM(RTRIM(ISNULL(@MileageAtReturn, N''))), N'') AS int);
DECLARE @msg nvarchar(400) = NULL;
DECLARE @done bit = 0;
DECLARE @status nvarchar(30);
DECLARE @resNo nvarchar(30);
DECLARE @end datetimeoffset;
DECLARE @total decimal(18,2);
DECLARE @bal decimal(18,2);
DECLARE @vid uniqueidentifier;
DECLARE @lateMin int = 0;
DECLARE @lateDays int = 0;
DECLARE @extra decimal(18,2) = 0;
DECLARE @dueAmt decimal(18,2) = 0;
DECLARE @custName nvarchar(200) = N'';
DECLARE @custEmail nvarchar(256) = N'';
DECLARE @notifTitle nvarchar(150) = NULL;
DECLARE @notifMsg nvarchar(1000) = NULL;

IF @isStaff = 0 SET @msg = N'Only NOVARO staff can save a return.';
ELSE IF @late IS NULL OR @pen IS NULL OR @dmg IS NULL SET @msg = N'Please enter the amounts as numbers, for example 150 or 150.50.';
ELSE IF @late < 0 OR @pen < 0 OR @dmg < 0 SET @msg = N'Amounts cannot be negative.';
ELSE IF @pen > 0 AND @penDesc IS NULL SET @msg = N'Please describe the penalty (for example traffic fine, fuel, cleaning).';
ELSE IF @hadDmg = 1 AND @dmgDesc IS NULL SET @msg = N'Please describe the damage or accident.';
ELSE IF LTRIM(RTRIM(ISNULL(@MileageAtReturn, N''))) <> N'' AND (@km IS NULL OR @km < 0) SET @msg = N'Please enter the mileage as a whole number.';

IF @msg IS NULL
BEGIN
  BEGIN TRAN;
  SELECT @status = r.Status, @resNo = r.ReservationNumber, @end = r.EndDate, @total = r.TotalPrice, @vid = r.VehicleId,
         @custName = LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))), @custEmail = u.Username
  FROM rntldf.Reservations r WITH (UPDLOCK, HOLDLOCK)
  JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
  JOIN dbo.KUser u ON u.Id = cp.UserId
  WHERE r.Id = @rid;

  IF @status IS NULL SET @msg = N'Booking not found. Please refresh the list.';
  ELSE IF @status <> N'Active' SET @msg = N'Only picked-up cars can be returned.';
  ELSE
  BEGIN
    SET @lateMin = CASE WHEN @now > @end THEN DATEDIFF(MINUTE, @end, @now) ELSE 0 END;
    SET @lateDays = CASE WHEN @lateMin > 60 THEN CAST(CEILING(@lateMin / 1440.0) AS int) ELSE 0 END;
    SELECT TOP 1 @bal = Amount FROM rntldf.Payments WHERE ReservationId = @rid AND PaymentMethod = N'Balance at return' ORDER BY CreatedAt;
    IF @bal IS NULL
    BEGIN
      SET @bal = @total - ROUND(@total * 0.40, 2);
      INSERT INTO rntldf.Payments (Id, ReservationId, Amount, PaymentMethod, Status, TransactionReference, PaidAt, CreatedAt)
      VALUES (NEWID(), @rid, @bal, N'Balance at return', N'Pending', NULL, NULL, SYSDATETIMEOFFSET());
    END
    SET @extra = @late + @pen + @dmg;
    SET @dueAmt = @bal + @extra;

    INSERT INTO rntldf.ReturnReports (Id, ReservationId, ActualReturnAt, LateMinutes, LateDays, LateFee, PenaltyDescription, PenaltyFee,
                                      HadDamage, DamageDescription, DamageFee, MileageAtReturn, StaffNotes, BalanceAmount, ExtraTotal, AmountDue, CreatedBy, CreatedAt)
    VALUES (NEWID(), @rid, @now, @lateMin, @lateDays, @late, @penDesc, @pen, @hadDmg, @dmgDesc, @dmg, @km, @notes, @bal, @extra, @dueAmt, @Username, SYSDATETIMEOFFSET());

    IF @extra > 0
      INSERT INTO rntldf.Payments (Id, ReservationId, Amount, PaymentMethod, Status, TransactionReference, PaidAt, CreatedAt)
      VALUES (NEWID(), @rid, @extra, N'Extra charges', N'Pending', NULL, NULL, DATEADD(SECOND, 2, SYSDATETIMEOFFSET()));

    UPDATE rntldf.Reservations SET Status = N'Returned', ReturnedAt = @now, HandledBy = @Username WHERE Id = @rid;
    IF @km IS NOT NULL UPDATE rntldf.Vehicles SET Mileage = @km WHERE Id = @vid AND Mileage < @km;

    SET @done = 1;
    SET @msg = CONCAT(N'Return saved. A bill of €', FORMAT(@dueAmt, 'N2'), N' (remaining rental €', FORMAT(@bal, 'N2'),
                      N' + extra costs €', FORMAT(@extra, 'N2'), N') was sent to ', @custName, N'.');
    -- notification + e-mail for the customer: return report and the amount to pay
    SET @notifTitle = CONCAT(N'NOVARO · Return report and final bill for ', @resNo);
    SET @notifMsg = CONCAT(N'Dear ', @custName, N', thank you for returning your car (booking ', @resNo, N'). Return report: ',
      CONCAT_WS(N' · ', CASE WHEN @late > 0 THEN CONCAT(N'late return €', FORMAT(@late, 'N2')) ELSE N'returned on time' END,
                       CASE WHEN @pen > 0 OR @penDesc IS NOT NULL THEN CONCAT(N'penalty: ', ISNULL(@penDesc, N'-'), N' €', FORMAT(@pen, 'N2')) END,
                       CASE WHEN @hadDmg = 1 THEN CONCAT(N'damage: ', ISNULL(@dmgDesc, N'-'), N' €', FORMAT(@dmg, 'N2')) END,
                       CASE WHEN @notes IS NOT NULL THEN CONCAT(N'notes: ', @notes) END),
      N'. Amount to pay: €', FORMAT(@dueAmt, 'N2'), N' (remaining rental €', FORMAT(@bal, 'N2'), N' + extra costs €', FORMAT(@extra, 'N2'),
      N'). Please sign in and pay under MY BOOKINGS with the PAY NOW button.');
    INSERT INTO rntldf.CustomerNotifications (ReservationId, Username, Kind, Title, Message, EmailSentAt)
    VALUES (@rid, @custEmail, N'Bill', @notifTitle, @notifMsg, SYSDATETIMEOFFSET());
  END
  IF @done = 1 COMMIT TRAN; ELSE ROLLBACK TRAN;
END

SELECT @done AS Success, ISNULL(@msg, N'') AS Message,
       ISNULL(@resNo, N'') AS ReservationNumber, @custName AS CustomerName, @custEmail AS CustomerEmail,
       @dueAmt AS AmountDue, CONCAT(N'€', FORMAT(@dueAmt, 'N2')) AS AmountDueText,
       CONCAT(N'€', FORMAT(ISNULL(@bal, 0), 'N2')) AS BalanceText, CONCAT(N'€', FORMAT(@extra, 'N2')) AS ExtraText,
       @done AS SendEmail, ISNULL(@custEmail, N'') AS EmailTo, ISNULL(@notifTitle, N'') AS EmailSubject,
       CASE WHEN @notifMsg IS NULL THEN N'' ELSE CONCAT(@notifMsg, N' Thank you for choosing NOVARO Luxury Car Rental.') END AS EmailBody


-- ============================================================
-- 2. Load a rental for return, with a suggested late fee
-- ============================================================
SET NOCOUNT ON;
-- Türkiye wall-clock time, the same convention the booking dates are saved in
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @today date = CAST(@now AS date);
DECLARE @isStaff bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1) THEN 1 ELSE 0 END;

SELECT TOP 1
  CAST(r.Id AS nvarchar(36)) AS ReservationId,
  r.ReservationNumber,
  LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))) AS CustomerName,
  CONCAT(m.Brand, N' ', m.Model, N' · ', v.PlateNumber) AS CarLine,
  ISNULL(b.Name, N'') AS BranchName,
  FORMAT(r.EndDate, 'ddd d MMM yyyy, HH:mm') AS PlannedReturnText,
  FORMAT(@now, 'ddd d MMM yyyy, HH:mm') AS ActualReturnText,
  lt.LateMin AS LateMinutes,
  ld.LateDays,
  CASE WHEN lt.LateMin = 0 THEN N'Returned on time'
       WHEN lt.LateMin <= 60 THEN CONCAT(lt.LateMin, N' min late (inside the 1 hour grace time, no late fee)')
       ELSE CONCAT(N'Late by ', CASE WHEN lt.LateMin >= 1440 THEN CONCAT(lt.LateMin / 1440, N' d ') ELSE N'' END, (lt.LateMin % 1440) / 60, N' h ', lt.LateMin % 60, N' min → charged as ', ld.LateDays, CASE WHEN ld.LateDays = 1 THEN N' extra day' ELSE N' extra days' END) END AS LateText,
  r.DailyRate,
  CONCAT(N'€', FORMAT(r.DailyRate, 'N0'), N' / day') AS DailyText,
  CAST(ld.LateDays * r.DailyRate AS decimal(18,2)) AS SuggestedLateFee,
  CONCAT(N'Suggested late fee: ', ld.LateDays, CASE WHEN ld.LateDays = 1 THEN N' day' ELSE N' days' END, N' × €', FORMAT(r.DailyRate, 'N0'), N' = €', FORMAT(ld.LateDays * r.DailyRate, 'N0')) AS SuggestedLateFeeText,
  CAST(ISNULL(bal.Amount, r.TotalPrice - ROUND(r.TotalPrice * 0.40, 2)) AS decimal(18,2)) AS BalanceAmount,
  CONCAT(N'Remaining rental (60', NCHAR(37), N'): €', FORMAT(ISNULL(bal.Amount, r.TotalPrice - ROUND(r.TotalPrice * 0.40, 2)), 'N0')) AS BalanceText,
  v.Mileage AS CurrentMileage,
  CAST(CASE WHEN r.Status = N'Active' THEN 1 ELSE 0 END AS bit) AS CanReturn
FROM rntldf.Reservations r
JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
JOIN dbo.KUser u ON u.Id = cp.UserId
JOIN rntldf.Vehicles v ON v.Id = r.VehicleId
JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
LEFT JOIN rntldf.VehicleModelColors c ON c.Id = v.ColorId
LEFT JOIN rntldf.Branches b ON b.Id = r.PickupBranchId
OUTER APPLY (SELECT TOP 1 Amount FROM rntldf.Payments WHERE ReservationId = r.Id AND PaymentMethod = N'Balance at return' ORDER BY CreatedAt) bal
CROSS APPLY (SELECT CASE WHEN @now > r.EndDate THEN DATEDIFF(MINUTE, r.EndDate, @now) ELSE 0 END AS LateMin) lt
CROSS APPLY (SELECT CASE WHEN lt.LateMin > 60 THEN CAST(CEILING(lt.LateMin / 1440.0) AS int) ELSE 0 END AS LateDays) ld
WHERE @isStaff = 1 AND CAST(r.Id AS nvarchar(36)) = @ReservationId
