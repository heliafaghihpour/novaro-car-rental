-- NOVARO Car Rental | Payments: deposit and final bill
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Pay the 40% booking deposit
-- ============================================================
SET NOCOUNT ON;
DECLARE @ref nvarchar(40) = CONCAT(N'PAY-', FORMAT(SYSDATETIMEOFFSET(), 'yyyyMMddHHmm'), N'-',
                                 LEFT(REPLACE(CAST(NEWID() AS nvarchar(36)), N'-', N''), 6));
DECLARE @done int = 0;
DECLARE @msg nvarchar(300) = NULL;

-- card checks (the card details are only checked, never stored)
DECLARE @name nvarchar(200) = LTRIM(RTRIM(ISNULL(@CardName, N'')));
DECLARE @num  nvarchar(50)  = REPLACE(REPLACE(REPLACE(ISNULL(@CardNumber, N''), N' ', N''), N'_', N''), N'-', N'');
DECLARE @exp  nvarchar(10)  = REPLACE(REPLACE(ISNULL(@CardExpiry, N''), N'_', N''), N' ', N'');
DECLARE @cvc  nvarchar(10)  = REPLACE(REPLACE(ISNULL(@CardCvc, N''), N'_', N''), N' ', N'');
DECLARE @mm int = CASE WHEN LEN(@exp) = 5 AND SUBSTRING(@exp, 3, 1) = N'/' THEN TRY_CAST(LEFT(@exp, 2) AS int) END;
DECLARE @yy int = CASE WHEN LEN(@exp) = 5 AND SUBSTRING(@exp, 3, 1) = N'/' THEN TRY_CAST(RIGHT(@exp, 2) AS int) END;

IF LEN(@name) < 3
  SET @msg = N'Please enter the name on the card.';
ELSE IF LEN(@num) <> 16 OR @num LIKE N'%[^0-9]%'
  SET @msg = N'The card number must be 16 digits.';
ELSE IF @mm IS NULL OR @yy IS NULL OR @mm < 1 OR @mm > 12
  SET @msg = N'Please enter the expiry date as MM/YY, for example 01/27.';
ELSE IF EOMONTH(DATEFROMPARTS(2000 + @yy, @mm, 1)) < CAST(SYSDATETIMEOFFSET() AS date)
  SET @msg = N'This card has expired. Please use another card.';
ELSE IF LEN(@cvc) <> 3 OR @cvc LIKE N'%[^0-9]%'
  SET @msg = N'The CVC must be the 3 digits on the back of the card.';

-- payment of the 40% booking deposit.
-- Only the customer's own, still-open booking can be paid, within the 30 minute hold (BR-13).
-- The 60% balance stays Pending until return.
IF @msg IS NULL
BEGIN
  UPDATE p
  SET Status = N'Paid',
      PaidAt = SYSDATETIMEOFFSET(),
      PaymentMethod = N'Booking deposit - Card',
      TransactionReference = @ref
  FROM rntldf.Payments p
  JOIN rntldf.Reservations r ON r.Id = p.ReservationId
  JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
  JOIN dbo.KUser u ON u.Id = cp.UserId
  WHERE CAST(r.Id AS nvarchar(36)) = @ReservationId
    AND u.Username = @Username
    AND p.Status = N'Pending'
    AND p.PaymentMethod = N'Booking deposit'
    AND r.Status IN (N'Pending', N'Confirmed')
    AND r.CreatedAt >= DATEADD(MINUTE, -30, SYSDATETIMEOFFSET());
  SET @done = @@ROWCOUNT;
  IF @done = 0
    SET @msg = N'This deposit cannot be paid. It is already paid, cancelled, or the 30 minute hold has ended. Please book again.';
END

-- tidy older test rows written before the wording change
UPDATE rntldf.Payments SET PaymentMethod = N'Booking deposit - Card', TransactionReference = REPLACE(TransactionReference, N'DEMO-', N'PAY-')
WHERE PaymentMethod = N'Booking deposit - Card (demo)';

SELECT CAST(CASE WHEN @done > 0 THEN 1 ELSE 0 END AS bit) AS Success,
       CASE WHEN @done > 0 THEN @ref ELSE N'' END AS Reference,
       ISNULL(@msg, N'Payment completed. Thank you for choosing NOVARO! The rest is paid when you return the car.') AS Message;


-- ============================================================
-- 2. Pay the final bill and complete the rental
-- ============================================================
SET NOCOUNT ON;
SET XACT_ABORT ON;  -- any error undoes the whole step
DECLARE @ref nvarchar(40) = CONCAT(N'PAY-', FORMAT(SYSDATETIMEOFFSET(), 'yyyyMMddHHmm'), N'-',
                                 LEFT(REPLACE(CAST(NEWID() AS nvarchar(36)), N'-', N''), 6));
DECLARE @done int = 0;
DECLARE @msg nvarchar(300) = NULL;
DECLARE @rid uniqueidentifier = TRY_CAST(@ReservationId AS uniqueidentifier);
DECLARE @paid decimal(18,2) = 0;
DECLARE @resNo nvarchar(30) = NULL;
DECLARE @custName nvarchar(200) = NULL;
DECLARE @carName nvarchar(200) = NULL;
DECLARE @extraTxt nvarchar(800) = NULL;
DECLARE @notifTitle nvarchar(150) = NULL;
DECLARE @notifMsg nvarchar(1000) = NULL;
DECLARE @nl nvarchar(2) = NCHAR(13) + NCHAR(10);  -- line break for the e-mail text

-- card checks (the card details are only checked, never stored)
DECLARE @name nvarchar(200) = LTRIM(RTRIM(ISNULL(@CardName, N'')));
DECLARE @num  nvarchar(50)  = REPLACE(REPLACE(REPLACE(ISNULL(@CardNumber, N''), N' ', N''), N'_', N''), N'-', N'');
DECLARE @exp  nvarchar(10)  = REPLACE(REPLACE(ISNULL(@CardExpiry, N''), N'_', N''), N' ', N'');
DECLARE @cvc  nvarchar(10)  = REPLACE(REPLACE(ISNULL(@CardCvc, N''), N'_', N''), N' ', N'');
DECLARE @mm int = CASE WHEN LEN(@exp) = 5 AND SUBSTRING(@exp, 3, 1) = N'/' THEN TRY_CAST(LEFT(@exp, 2) AS int) END;
DECLARE @yy int = CASE WHEN LEN(@exp) = 5 AND SUBSTRING(@exp, 3, 1) = N'/' THEN TRY_CAST(RIGHT(@exp, 2) AS int) END;

IF LEN(@name) < 3
  SET @msg = N'Please enter the name on the card.';
ELSE IF LEN(@num) <> 16 OR @num LIKE N'%[^0-9]%'
  SET @msg = N'The card number must be 16 digits.';
ELSE IF @mm IS NULL OR @yy IS NULL OR @mm < 1 OR @mm > 12
  SET @msg = N'Please enter the expiry date as MM/YY, for example 01/27.';
ELSE IF EOMONTH(DATEFROMPARTS(2000 + @yy, @mm, 1)) < CAST(SYSDATETIMEOFFSET() AS date)
  SET @msg = N'This card has expired. Please use another card.';
ELSE IF LEN(@cvc) <> 3 OR @cvc LIKE N'%[^0-9]%'
  SET @msg = N'The CVC must be the 3 digits on the back of the card.';

-- final payment: remaining 60% + extra costs from the return report.
-- Only the customer's own booking that is returned and not paid yet.
IF @msg IS NULL
BEGIN
  BEGIN TRAN;
  IF NOT EXISTS (SELECT 1 FROM rntldf.Reservations r WITH (UPDLOCK, HOLDLOCK)
                 JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
                 JOIN dbo.KUser u ON u.Id = cp.UserId
                 WHERE r.Id = @rid AND u.Username = @Username AND r.Status = N'Returned')
    SET @msg = N'There is nothing to pay for this booking. It may already be paid.';
  ELSE
  BEGIN
    SELECT @paid = ISNULL(SUM(Amount), 0) FROM rntldf.Payments
    WHERE ReservationId = @rid AND Status = N'Pending' AND PaymentMethod IN (N'Balance at return', N'Extra charges');
    UPDATE rntldf.Payments SET Status = N'Paid', PaidAt = SYSDATETIMEOFFSET(),
           TransactionReference = CONCAT(@ref, CASE WHEN PaymentMethod = N'Balance at return' THEN N'-B' ELSE N'-X' END)  -- references are unique per payment row
    WHERE ReservationId = @rid AND Status = N'Pending' AND PaymentMethod IN (N'Balance at return', N'Extra charges');
    UPDATE rntldf.Reservations SET Status = N'Completed', CompletedAt = SYSDATETIMEOFFSET() WHERE Id = @rid;
    SET @done = 1;
    -- notification + e-mail: everything is paid and the rental is completed
    SELECT @resNo = r.ReservationNumber, @custName = LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))), @carName = CONCAT(m.Brand, N' ', m.Model),
           @extraTxt = CONCAT_WS(N' · ', CASE WHEN rr.LateFee > 0 THEN CONCAT(N'late return €', FORMAT(rr.LateFee, 'N2')) END,
                                         CASE WHEN rr.PenaltyFee > 0 THEN CONCAT(N'penalty: ', ISNULL(rr.PenaltyDescription, N'-'), N' €', FORMAT(rr.PenaltyFee, 'N2')) END,
                                         CASE WHEN rr.DamageFee > 0 THEN CONCAT(N'damage: ', ISNULL(rr.DamageDescription, N'-'), N' €', FORMAT(rr.DamageFee, 'N2')) END)
    FROM rntldf.Reservations r
    JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
    JOIN dbo.KUser u ON u.Id = cp.UserId
    JOIN rntldf.Vehicles v ON v.Id = r.VehicleId
    JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
    LEFT JOIN rntldf.ReturnReports rr ON rr.ReservationId = r.Id
    WHERE r.Id = @rid;
    SET @notifTitle = CONCAT(N'NOVARO · Payment received, booking ', @resNo, N' completed');
    SET @notifMsg = CONCAT(N'Dear ', @custName, N', we received your final payment of €', FORMAT(@paid, 'N2'), N' for booking ', @resNo, N' (', @carName, N'). Payment reference: ', @ref, N'.',
                           CASE WHEN NULLIF(@extraTxt, N'') IS NOT NULL THEN CONCAT(N' Extra costs included: ', @extraTxt, N'.') ELSE N'' END,
                           N' Your rental is now completed. Thank you for driving with NOVARO!');
    INSERT INTO rntldf.CustomerNotifications (ReservationId, Username, Kind, Title, Message, EmailSentAt)
    VALUES (@rid, @Username, N'Completed', @notifTitle, @notifMsg, SYSDATETIMEOFFSET());
  END
  IF @done = 1 COMMIT TRAN; ELSE ROLLBACK TRAN;
END

SELECT CAST(CASE WHEN @done > 0 THEN 1 ELSE 0 END AS bit) AS Success,
       CASE WHEN @done > 0 THEN @ref ELSE N'' END AS Reference,
       CONCAT(N'€', FORMAT(@paid, 'N2')) AS AmountPaidText,
       ISNULL(@msg, CONCAT(N'Payment of €', FORMAT(@paid, 'N2'), N' completed. Your booking is now closed. Thank you for driving with NOVARO!')) AS Message,
       CAST(CASE WHEN @done > 0 THEN 1 ELSE 0 END AS bit) AS SendEmail, ISNULL(@Username, N'') AS EmailTo,
       CASE WHEN @done > 0 THEN CONCAT(N'Thank you for choosing NOVARO · Rental ', @resNo, N' completed') ELSE N'' END AS EmailSubject,
       -- professional thank-you e-mail sent when the rental is completed (final bill paid)
       CASE WHEN @done = 0 THEN N'' ELSE CONCAT(
         N'Dear ', @custName, N',', @nl, @nl,
         N'Thank you for choosing NOVARO Luxury Car Rental. We have received your final payment of €', FORMAT(@paid, 'N2'),
         N' and your rental ', @resNo, N' (', @carName, N') is now completed.', @nl, @nl,
         N'Payment reference: ', @ref, @nl,
         CASE WHEN NULLIF(@extraTxt, N'') IS NOT NULL THEN CONCAT(N'Extra costs included: ', @extraTxt, @nl) ELSE N'' END, @nl,
         N'It was a pleasure to have you behind the wheel. We hope every kilometre lived up to the NOVARO standard, and we look forward to welcoming you again on your next journey.', @nl, @nl,
         N'You can review the full summary of this booking at any time under MY BOOKINGS on the NOVARO website. If you have any questions, our team is always happy to help on the SUPPORT page.', @nl, @nl,
         N'Kind regards,', @nl, N'The NOVARO Team', @nl, N'NOVARO Luxury Car Rental · Istanbul') END AS EmailBody


-- ============================================================
-- 3. Final bill, including any extra charges
-- ============================================================
SET NOCOUNT ON;
-- Türkiye wall-clock time, the same convention the booking dates are saved in
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @today date = CAST(@now AS date);
DECLARE @isStaff bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1) THEN 1 ELSE 0 END;

SELECT TOP 1
  CAST(r.Id AS nvarchar(36)) AS ReservationId,
  r.ReservationNumber,
  r.Status,
  LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))) AS CustomerName,
  u.Username AS CustomerEmail,
  ISNULL(cp.PhoneNumber, N'') AS CustomerPhone,
  ISNULL(cp.LicenseNumber, N'') AS LicenseNumber,
  CONCAT(m.Brand, N' ', m.Model, N' · ', v.PlateNumber) AS CarLine,
  ISNULL(b.Name, N'') AS BranchName,
  CONCAT(N'Planned return: ', FORMAT(r.EndDate, 'ddd d MMM yyyy, HH:mm')) AS PlannedReturnLine,
  CONCAT(N'Returned: ', FORMAT(rr.ActualReturnAt, 'ddd d MMM yyyy, HH:mm')) AS ActualReturnLine,
  CASE WHEN rr.LateMinutes = 0 THEN N'Returned on time'
       WHEN rr.LateMinutes <= 60 THEN CONCAT(N'Returned ', rr.LateMinutes, N' min late (inside the 1 hour grace time)')
       ELSE CONCAT(N'Returned ', CASE WHEN rr.LateMinutes >= 1440 THEN CONCAT(rr.LateMinutes / 1440, N' d ') ELSE N'' END, (rr.LateMinutes % 1440) / 60, N' h ', rr.LateMinutes % 60, N' min late') END AS LateLine,
  CONCAT(N'Late return fee: €', FORMAT(rr.LateFee, 'N2')) AS LateFeeLine,
  CONCAT(N'Penalties: ', ISNULL(rr.PenaltyDescription, N''), N' · €', FORMAT(rr.PenaltyFee, 'N2')) AS PenaltyLine,
  CONCAT(N'Damage / accident: ', ISNULL(rr.DamageDescription, N''), N' · €', FORMAT(rr.DamageFee, 'N2')) AS DamageLine,
  CONCAT(N'Staff notes: ', ISNULL(rr.StaffNotes, N'')) AS NotesLine,
  CONCAT(N'Remaining rental (60', NCHAR(37), N'): €', FORMAT(rr.BalanceAmount, 'N2')) AS BalanceLine,
  CONCAT(N'Extra costs: €', FORMAT(rr.ExtraTotal, 'N2')) AS ExtraLine,
  CONCAT(N'Total to pay: €', FORMAT(rr.AmountDue, 'N2')) AS AmountDueLine,
  CONCAT_WS(N' ',
    CASE WHEN rr.LateMinutes = 0 THEN N'Returned on time.'
         ELSE CONCAT(N'Returned ', CASE WHEN rr.LateMinutes >= 1440 THEN CONCAT(rr.LateMinutes / 1440, N' d ') ELSE N'' END,
                     (rr.LateMinutes % 1440) / 60, N' h ', rr.LateMinutes % 60, N' min late.') END,
    CASE WHEN rr.PenaltyFee > 0 OR rr.PenaltyDescription IS NOT NULL THEN CONCAT(N'Penalties: ', ISNULL(rr.PenaltyDescription, N'-'), N' (€', FORMAT(rr.PenaltyFee, 'N0'), N').') END,
    CASE WHEN rr.HadDamage = 1 OR rr.DamageFee > 0 THEN CONCAT(N'Damage / accident: ', ISNULL(rr.DamageDescription, N'-'), N' (€', FORMAT(rr.DamageFee, 'N0'), N').') END,
    CASE WHEN rr.StaffNotes IS NOT NULL THEN CONCAT(N'Notes: ', rr.StaffNotes) END) AS ReportSummaryText,
  CASE WHEN rr.ExtraTotal = 0 THEN N'Extra costs: none'
       ELSE CONCAT(N'Extra costs €', FORMAT(rr.ExtraTotal, 'N0'), N': ',
                   CONCAT_WS(N' · ', CASE WHEN rr.LateFee > 0 THEN CONCAT(N'late return €', FORMAT(rr.LateFee, 'N0')) END,
                                     CASE WHEN rr.PenaltyFee > 0 THEN CONCAT(N'penalties €', FORMAT(rr.PenaltyFee, 'N0')) END,
                                     CASE WHEN rr.DamageFee > 0 THEN CONCAT(N'damage €', FORMAT(rr.DamageFee, 'N0')) END)) END AS ExtrasDetailLine,
  rr.AmountDue,
  CONCAT(N'€', FORMAT(rr.AmountDue, 'N2')) AS AmountDueText,
  CAST(CASE WHEN rr.LateFee > 0 THEN 1 ELSE 0 END AS bit) AS ShowLateFee,
  CAST(CASE WHEN rr.PenaltyFee > 0 OR rr.PenaltyDescription IS NOT NULL THEN 1 ELSE 0 END AS bit) AS ShowPenalty,
  CAST(CASE WHEN rr.HadDamage = 1 OR rr.DamageFee > 0 THEN 1 ELSE 0 END AS bit) AS ShowDamage,
  CAST(CASE WHEN rr.StaffNotes IS NOT NULL THEN 1 ELSE 0 END AS bit) AS ShowNotes,
  CAST(CASE WHEN r.Status = N'Completed' THEN 1 ELSE 0 END AS bit) AS IsPaid,
  CAST(CASE WHEN r.Status = N'Returned' AND u.Username = @Username THEN 1 ELSE 0 END AS bit) AS CanPay,
  CASE WHEN r.Status = N'Completed' THEN CONCAT(N'Paid in full on ', FORMAT(DATEADD(HOUR, 3, CAST(r.CompletedAt AS datetime2)), 'd MMM yyyy, HH:mm'))
       ELSE N'Payment required' END AS PaymentStatusText,
  CONCAT(N'Report by ', COALESCE((SELECT TOP 1 NULLIF(sm.FullName, N'') FROM rntldf.StaffMembers sm WHERE sm.Username = rr.CreatedBy), rr.CreatedBy, N''), N' · ', FORMAT(DATEADD(HOUR, 3, CAST(rr.CreatedAt AS datetime2)), 'd MMM yyyy, HH:mm')) AS ReportByLine
FROM rntldf.Reservations r
JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
JOIN dbo.KUser u ON u.Id = cp.UserId
JOIN rntldf.Vehicles v ON v.Id = r.VehicleId
JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
LEFT JOIN rntldf.VehicleModelColors c ON c.Id = v.ColorId
LEFT JOIN rntldf.Branches b ON b.Id = r.PickupBranchId
JOIN rntldf.ReturnReports rr ON rr.ReservationId = r.Id
WHERE CAST(r.Id AS nvarchar(36)) = @ReservationId
  AND (@isStaff = 1 OR u.Username = @Username)


-- ============================================================
-- 4. Booking summary
-- ============================================================
SELECT TOP 1
  CAST(r.Id AS nvarchar(36)) AS ReservationId,
  r.ReservationNumber,
  r.Status,
  CASE WHEN p.Status = N'Paid' AND r.Status IN (N'Pending', N'Confirmed') THEN N'Payment completed. Thank you for choosing NOVARO! We will confirm your booking shortly.' ELSE
  CASE r.Status
    WHEN N'Pending'   THEN N'Novaro will review and confirm your booking shortly.'
    WHEN N'Confirmed' THEN N'Your booking is confirmed. We look forward to seeing you.'
    WHEN N'Active'    THEN N'Enjoy your drive.'
    WHEN N'Completed' THEN N'Thank you for driving with Novaro.'
    WHEN N'Cancelled' THEN N'This booking has been cancelled.'
    ELSE N'' END END AS StatusMessage,
  m.Brand + N' ' + m.Model AS CarName,
  m.BrandLogoUrl,
  c.ColorName,
  COALESCE(NULLIF(c.CutoutImage, N''), NULLIF(c.FrontImageUrl, N''), m.FleetCardImageUrl) AS CarImage,
  v.PlateNumber,
  b.Name AS BranchName, b.Address AS BranchAddress, ISNULL(b.PhoneNumber, N'') AS BranchPhone,
  FORMAT(r.StartDate, 'ddd d MMM yyyy, HH:mm') AS PickupText,
  FORMAT(r.EndDate, 'ddd d MMM yyyy, HH:mm') AS ReturnText,
  CAST(CEILING(DATEDIFF(MINUTE, r.StartDate, r.EndDate) / 1440.0) AS int) AS Days,
  CONCAT(N'€', FORMAT(r.DailyRate, 'N0'), N' / day') AS DailyText,
  CONCAT(N'€', FORMAT(r.TotalPrice, 'N0')) AS TotalText,
  CONCAT(N'€', FORMAT(ROUND(r.TotalPrice * 0.40, 2), 'N0')) AS DepositText,
  r.TotalPrice, r.DepositAmount,
  ISNULL(r.Notes, N'') AS Notes,
  FORMAT(DATEADD(HOUR, 3, CAST(r.CreatedAt AS datetime2)), 'd MMM yyyy, HH:mm') AS CreatedText,
  ISNULL(p.Status, N'Pending') AS PaymentStatus,
  ISNULL(p.PaymentMethod, N'') AS PaymentMethod,
  ISNULL(p.TransactionReference, N'') AS PaymentReference,
  CONCAT(N'Booking ', r.ReservationNumber) AS RefLine,
  CONCAT(N'Pickup: ', FORMAT(r.StartDate, 'ddd d MMM yyyy, HH:mm')) AS PickupLine,
  CONCAT(N'Return: ', FORMAT(r.EndDate, 'ddd d MMM yyyy, HH:mm'), N' (same branch)') AS ReturnLine,
  CONCAT(N'Colour: ', c.ColorName) AS ColourLine,
  CONCAT(b.Name, N' · ', b.Address) AS BranchLine,
  CONCAT(CAST(CEILING(DATEDIFF(MINUTE, r.StartDate, r.EndDate) / 1440.0) AS int), N' days × €', FORMAT(r.DailyRate, 'N0'), N' / day') AS RentalLine,
  CONCAT(N'Booking deposit (40', NCHAR(37), N'): €', FORMAT(ROUND(r.TotalPrice * 0.40, 2), 'N0'), CASE WHEN p.Status = N'Paid' THEN N' (paid)' ELSE N' (due now)' END) AS DepositLine,
  CONCAT(N'Pay at return: €', FORMAT(r.TotalPrice - ROUND(r.TotalPrice * 0.40, 2), 'N0'), N' + any damage, fines or penalties') AS BalanceLine,
  CONCAT(N'Total rental: €', FORMAT(r.TotalPrice, 'N0')) AS TotalLine,
  CONCAT(N'Status: ', r.Status) AS StatusLine,
  CONCAT(N'Deposit: ', CASE WHEN p.Status = N'Paid' THEN N'Paid' WHEN p.Status = N'Refunded' THEN N'Refunded' ELSE N'Not paid yet' END,
         CASE WHEN ISNULL(p.TransactionReference, N'') <> N'' THEN N' · Ref ' + p.TransactionReference ELSE N'' END) AS PaymentLine,
  CAST(CASE WHEN p.Status = N'Paid' THEN 1 ELSE 0 END AS bit) AS IsPaid,
  CAST(CASE WHEN p.Status = N'Pending' AND r.Status IN (N'Pending', N'Confirmed') THEN 1 ELSE 0 END AS bit) AS CanPay
FROM rntldf.Reservations r
JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
JOIN dbo.KUser u ON u.Id = cp.UserId
JOIN rntldf.Vehicles v ON v.Id = r.VehicleId
JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
JOIN rntldf.VehicleModelColors c ON c.Id = v.ColorId
JOIN rntldf.Branches b ON b.Id = r.PickupBranchId
OUTER APPLY (SELECT TOP 1 Status, PaymentMethod, TransactionReference FROM rntldf.Payments
             WHERE ReservationId = r.Id AND LEFT(PaymentMethod, 15) = N'Booking deposit'
             ORDER BY CreatedAt) p   -- the 40% booking deposit row
WHERE CAST(r.Id AS nvarchar(36)) = @ReservationId
  AND u.Username = @Username
