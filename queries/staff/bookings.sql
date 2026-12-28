-- NOVARO Car Rental | Bookings: confirm, reject, cancel and hand over
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Confirm, reject, cancel or hand over a booking
-- ============================================================
SET NOCOUNT ON;
SET XACT_ABORT ON;  -- any error undoes the whole step
-- Türkiye wall-clock time, the same convention the booking dates are saved in
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @today date = CAST(@now AS date);
DECLARE @isStaff bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1) THEN 1 ELSE 0 END;
DECLARE @op nvarchar(20) = LTRIM(RTRIM(ISNULL(@Operation, N'')));
DECLARE @noteTxt nvarchar(500) = NULLIF(LTRIM(RTRIM(ISNULL(@Note, N''))), N'');
DECLARE @rid uniqueidentifier = TRY_CAST(@ReservationId AS uniqueidentifier);
DECLARE @status nvarchar(30) = NULL;
DECLARE @resNo nvarchar(30) = NULL;
DECLARE @depPaid bit = 0;
DECLARE @start datetimeoffset = NULL;
DECLARE @msg nvarchar(400) = NULL;
DECLARE @done bit = 0;
DECLARE @custEmail nvarchar(256) = NULL;
DECLARE @custName nvarchar(200) = NULL;
DECLARE @carName nvarchar(200) = NULL;
DECLARE @branchName nvarchar(200) = NULL;
DECLARE @depAmt decimal(18,2) = 0;
DECLARE @notifKind nvarchar(20) = NULL;
DECLARE @notifTitle nvarchar(150) = NULL;
DECLARE @notifMsg nvarchar(1000) = NULL;

IF @isStaff = 0
  SET @msg = N'Only NOVARO staff can change bookings.';
ELSE
BEGIN
  BEGIN TRAN;
  SELECT @status = r.Status, @resNo = r.ReservationNumber, @start = r.StartDate,
         @custEmail = u.Username, @custName = LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))),
         @carName = CONCAT(m.Brand, N' ', m.Model), @branchName = b.Name,
         @depAmt = ISNULL((SELECT TOP 1 p2.Amount FROM rntldf.Payments p2 WHERE p2.ReservationId = r.Id AND LEFT(p2.PaymentMethod, 15) = N'Booking deposit' ORDER BY p2.CreatedAt), 0),
         @depPaid = CASE WHEN EXISTS (SELECT 1 FROM rntldf.Payments p WHERE p.ReservationId = r.Id
                                      AND LEFT(p.PaymentMethod, 15) = N'Booking deposit' AND p.Status = N'Paid') THEN 1 ELSE 0 END
  FROM rntldf.Reservations r WITH (UPDLOCK, HOLDLOCK)
  JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
  JOIN dbo.KUser u ON u.Id = cp.UserId
  JOIN rntldf.Vehicles v ON v.Id = r.VehicleId
  JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
  LEFT JOIN rntldf.Branches b ON b.Id = r.PickupBranchId
  WHERE r.Id = @rid;

  IF @status IS NULL
    SET @msg = N'Booking not found. Please refresh the list.';
  ELSE IF @op = N'Confirm'
  BEGIN
    IF @status <> N'Pending' SET @msg = CONCAT(N'Only bookings waiting for confirmation can be confirmed (this one is ', @status, N').');
    ELSE IF @depPaid = 0 SET @msg = N'The customer has not paid the 40% deposit yet.';
    ELSE BEGIN
      UPDATE rntldf.Reservations SET Status = N'Confirmed', ConfirmedAt = SYSDATETIMEOFFSET(), HandledBy = @Username,
             StaffNote = COALESCE(@noteTxt, StaffNote) WHERE Id = @rid;
      SET @done = 1; SET @msg = CONCAT(N'Booking ', @resNo, N' is confirmed.');
      SET @notifKind = N'Confirmed';
      SET @notifTitle = CONCAT(N'NOVARO · Your booking ', @resNo, N' is confirmed');
      SET @notifMsg = CONCAT(N'Dear ', @custName, N', your booking ', @resNo, N' for the ', @carName, N' is confirmed. Pick-up: ', FORMAT(@start, 'd MMM yyyy, HH:mm'), N' at ', ISNULL(@branchName, N'our branch'), N'. Please bring your driving licence and ID. The remaining 60% and any extra costs are paid after you return the car.');
    END
  END
  ELSE IF @op IN (N'Reject', N'Cancel')
  BEGIN
    IF @op = N'Reject' AND @status <> N'Pending' SET @msg = N'Only bookings waiting for confirmation can be rejected.';
    ELSE IF @op = N'Cancel' AND @status NOT IN (N'Pending', N'Confirmed') SET @msg = N'Only bookings that are not picked up yet can be cancelled.';
    ELSE BEGIN
      UPDATE rntldf.Reservations SET Status = N'Cancelled', CancelledAt = SYSDATETIMEOFFSET(), HandledBy = @Username,
             StaffNote = COALESCE(@noteTxt, StaffNote) WHERE Id = @rid;
      -- the paid deposit is given back, open payments are closed
      UPDATE rntldf.Payments SET Status = N'Refunded' WHERE ReservationId = @rid AND Status = N'Paid';
      UPDATE rntldf.Payments SET Status = N'Cancelled' WHERE ReservationId = @rid AND Status = N'Pending';
      SET @done = 1;
      SET @msg = CONCAT(N'Booking ', @resNo, CASE WHEN @op = N'Reject' THEN N' was rejected' ELSE N' was cancelled' END,
                        CASE WHEN @depPaid = 1 THEN N' and the deposit is marked as refunded.' ELSE N'.' END);
      SET @notifKind = CASE WHEN @op = N'Reject' THEN N'Rejected' ELSE N'Cancelled' END;
      SET @notifTitle = CASE WHEN @op = N'Reject' THEN CONCAT(N'NOVARO · Your booking ', @resNo, N' could not be accepted') ELSE CONCAT(N'NOVARO · Your booking ', @resNo, N' was cancelled') END;
      SET @notifMsg = CONCAT(N'Dear ', @custName, CASE WHEN @op = N'Reject' THEN N', we are sorry, NOVARO could not accept your booking ' ELSE N', your booking ' END, @resNo, N' for the ', @carName,
                             CASE WHEN @op = N'Reject' THEN N'.' ELSE N' was cancelled by NOVARO.' END,
                             CASE WHEN @depPaid = 1 THEN CONCAT(N' Your deposit of €', FORMAT(@depAmt, 'N2'), N' has been refunded.') ELSE N'' END,
                             ISNULL(N' Note from our team: ' + @noteTxt, N''));
    END
  END
  ELSE IF @op = N'Pickup'
  BEGIN
    IF @status <> N'Confirmed' SET @msg = N'Only confirmed bookings can be picked up.';
    ELSE IF CAST(@start AS date) > @today SET @msg = CONCAT(N'This car can be picked up from ', FORMAT(@start, 'd MMM yyyy'), N'.');
    ELSE BEGIN
      UPDATE rntldf.Reservations SET Status = N'Active', PickedUpAt = @now, HandledBy = @Username,
             StaffNote = COALESCE(@noteTxt, StaffNote) WHERE Id = @rid;
      SET @done = 1; SET @msg = CONCAT(N'Booking ', @resNo, N' is marked as picked up. Enjoy the drive!');
    END
  END
  ELSE
    SET @msg = N'Unknown action.';

  -- save a notification the customer sees in a pop-up the next time they open the site
  IF @done = 1 AND @notifKind IS NOT NULL
    INSERT INTO rntldf.CustomerNotifications (ReservationId, Username, Kind, Title, Message, EmailSentAt)
    VALUES (@rid, @custEmail, @notifKind, @notifTitle, @notifMsg, CASE WHEN @notifKind IN (N'Confirmed', N'Rejected') THEN SYSDATETIMEOFFSET() END);
  IF @done = 1 COMMIT TRAN; ELSE ROLLBACK TRAN;
END

SELECT @done AS Success, ISNULL(@msg, N'') AS Message,
  -- e-mail to the customer, only for confirmation and rejection
  CAST(CASE WHEN @done = 1 AND @notifKind IN (N'Confirmed', N'Rejected') THEN 1 ELSE 0 END AS bit) AS SendEmail,
  ISNULL(@custEmail, N'') AS EmailTo,
  ISNULL(@notifTitle, N'') AS EmailSubject,
  CASE WHEN @notifMsg IS NULL THEN N'' ELSE CONCAT(@notifMsg, N' You can see all details under MY BOOKINGS on the NOVARO website. Thank you for choosing NOVARO Luxury Car Rental.') END AS EmailBody


-- ============================================================
-- 2. List and filter bookings
-- ============================================================
SET NOCOUNT ON;
-- Türkiye wall-clock time, the same convention the booking dates are saved in
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
-- coloured flags for the payment column: green paid, red not paid, white refunded
DECLARE @fG nvarchar(4) = NCHAR(55357) + NCHAR(57314);
DECLARE @fR nvarchar(4) = NCHAR(55357) + NCHAR(56628);
DECLARE @fW nvarchar(4) = NCHAR(9898);
DECLARE @today date = CAST(@now AS date);
DECLARE @isStaff bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1) THEN 1 ELSE 0 END;
DECLARE @st nvarchar(30) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Status, N''))), N''), N'ALL');
IF @st = N'All' SET @st = NULL;
DECLARE @br nvarchar(36) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@BranchId, N''))), N''), N'ANY');
DECLARE @q nvarchar(100) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Search, N''))), N''), N'*');
-- release unpaid bookings after the 30 minute hold (BR-13)
IF @isStaff = 1
  UPDATE r SET Status = N'Cancelled', CancelledAt = SYSDATETIMEOFFSET()
  FROM rntldf.Reservations r
  WHERE r.Status = N'Pending' AND r.CreatedAt < DATEADD(MINUTE, -30, SYSDATETIMEOFFSET())
    AND NOT EXISTS (SELECT 1 FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid');

SELECT TOP 300
  CAST(r.Id AS nvarchar(36)) AS ReservationId,
  CONCAT(r.ReservationNumber, N'  ·  ',
    CASE
      WHEN r.Status = N'Pending' AND dep.Status = N'Paid' THEN N'Waiting for confirmation'
      WHEN r.Status = N'Pending' THEN N'Awaiting deposit'
      WHEN r.Status = N'Active' AND r.EndDate < @now THEN N'Picked up · OVERDUE'
      WHEN r.Status = N'Active' THEN N'Picked up'
      WHEN r.Status = N'Returned' THEN N'Returned · awaiting payment'
      WHEN r.Status = N'Confirmed' THEN NCHAR(9989) + N' Confirmed'
      WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL AND NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers sm WHERE sm.Username = r.HandledBy) THEN N'Cancelled by customer'
      WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL AND r.ConfirmedAt IS NULL THEN NCHAR(9940) + N' Rejected by staff'
      WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL THEN N'Cancelled by staff'
      WHEN r.Status = N'Cancelled' AND (dep.Status IS NULL OR dep.Status NOT IN (N'Paid', N'Refunded')) THEN N'Cancelled · deposit not paid'
      ELSE r.Status END) AS BookingCell,
  CONCAT(LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))), N'  ·  ', ISNULL(cp.PhoneNumber, N''), N'  ·  ', u.Username) AS CustomerCell,
  CONCAT(m.Brand, N' ', m.Model, N'  ·  ', v.PlateNumber, CASE WHEN c.ColorName IS NULL THEN N'' ELSE N'  ·  ' + c.ColorName END) AS CarCell,
  CONCAT(FORMAT(r.StartDate, 'd MMM HH:mm'), N' → ', FORMAT(r.EndDate, 'd MMM HH:mm'), N'  ·  ', ISNULL(b.Name, N'')) AS DatesCell,
  CONCAT(N'€', FORMAT(r.TotalPrice, 'N0'), N'  ·  ',
    CASE WHEN dep.Status = N'Paid' THEN @fG + N' deposit paid' WHEN dep.Status = N'Refunded' THEN @fW + N' deposit refunded' ELSE @fR + N' deposit not paid' END,
    CASE WHEN r.Status = N'Returned' THEN CONCAT(N'  ·  €', FORMAT(due.Amount, 'N0'), N' due') ELSE N'' END) AS MoneyCell,
  r.ReservationNumber,
  LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))) AS CustomerName,
  u.Username AS CustomerEmail,
  ISNULL(cp.PhoneNumber, N'') AS CustomerPhone,
  CONCAT(m.Brand, N' ', m.Model) AS CarName,
  v.PlateNumber,
  ISNULL(c.ColorName, N'') AS ColorName,
  ISNULL(b.Name, N'') AS BranchName,
  FORMAT(r.StartDate, 'd MMM yyyy, HH:mm') AS PickupText,
  FORMAT(r.EndDate, 'd MMM yyyy, HH:mm') AS ReturnText,
  CONCAT(FORMAT(r.StartDate, 'd MMM HH:mm'), N' → ', FORMAT(r.EndDate, 'd MMM HH:mm')) AS PeriodText,
  CAST(CEILING(DATEDIFF(MINUTE, r.StartDate, r.EndDate) / 1440.0) AS int) AS Days,
  CONCAT(N'€', FORMAT(r.TotalPrice, 'N0')) AS TotalText,
  CASE WHEN dep.Status = N'Paid' THEN CONCAT(N'€', FORMAT(dep.Amount, 'N0'), N' paid')
       WHEN dep.Status = N'Refunded' THEN N'Refunded' ELSE N'Not paid' END AS DepositText,
  r.Status,
  CASE
    WHEN r.Status = N'Pending' AND dep.Status = N'Paid' THEN N'Waiting for confirmation'
    WHEN r.Status = N'Pending' THEN N'Awaiting deposit'
    WHEN r.Status = N'Confirmed' THEN NCHAR(9989) + N' Confirmed'
    WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL AND NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers sm WHERE sm.Username = r.HandledBy) THEN N'Cancelled by customer'
    WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL AND r.ConfirmedAt IS NULL THEN NCHAR(9940) + N' Rejected by staff'
    WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL THEN N'Cancelled by staff'
    WHEN r.Status = N'Active' AND r.EndDate < @now THEN N'Picked up · Overdue'
    WHEN r.Status = N'Active' THEN N'Picked up'
    WHEN r.Status = N'Returned' THEN N'Returned · Awaiting payment'
    ELSE r.Status END AS StatusLabel,
  CAST(CASE WHEN r.Status = N'Pending' AND dep.Status = N'Paid' THEN 1 ELSE 0 END AS bit) AS CanConfirm,
  CAST(CASE WHEN r.Status = N'Pending' AND dep.Status = N'Paid' THEN 1 ELSE 0 END AS bit) AS CanReject,
  CAST(CASE WHEN r.Status = N'Confirmed' THEN 1 ELSE 0 END AS bit) AS CanPickup,
  CAST(CASE WHEN r.Status = N'Active' THEN 1 ELSE 0 END AS bit) AS CanReturn,
  CAST(CASE WHEN r.Status = N'Confirmed' THEN 1 ELSE 0 END AS bit) AS CanCancel,
  CAST(CASE WHEN r.Status IN (N'Returned', N'Completed') THEN 1 ELSE 0 END AS bit) AS HasReport,
  CAST(CASE WHEN r.Status = N'Active' AND r.EndDate < @now THEN 1 ELSE 0 END AS bit) AS IsOverdue,
  CASE WHEN r.Status = N'Returned' THEN CONCAT(N'€', FORMAT(due.Amount, 'N0'), N' due') ELSE N'' END AS AmountDueText,
  -- the staff decision, shown as a badge at the top of the Manage window
  CASE
    WHEN r.Status = N'Confirmed' THEN NCHAR(9989) + N' CONFIRMED BY STAFF'
    WHEN r.Status = N'Active' THEN NCHAR(9989) + N' CONFIRMED · PICKED UP'
    WHEN r.Status = N'Returned' THEN NCHAR(9989) + N' CONFIRMED · RETURNED'
    WHEN r.Status = N'Completed' THEN NCHAR(9989) + N' CONFIRMED · COMPLETED'
    WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL AND NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers sm WHERE sm.Username = r.HandledBy) THEN NCHAR(10006) + N' CANCELLED BY CUSTOMER'
    WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL AND r.ConfirmedAt IS NULL THEN NCHAR(9940) + N' REJECTED BY STAFF'
    WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL THEN NCHAR(10006) + N' CANCELLED BY STAFF'
    WHEN r.Status = N'Cancelled' THEN NCHAR(10006) + N' CANCELLED · NOT PAID'
    WHEN r.Status = N'Pending' AND dep.Status = N'Paid' THEN NCHAR(9203) + N' WAITING FOR DECISION'
    WHEN r.Status = N'Pending' THEN NCHAR(9203) + N' WAITING FOR DEPOSIT'
    ELSE UPPER(r.Status) END AS DecisionText,
  -- the saved return report (penalties, damage, late return, notes) for the Manage window
  CASE WHEN rr.ReservationId IS NULL THEN N'' ELSE CONCAT(N'RETURN REPORT · ', CONCAT_WS(N' · ',
    CASE WHEN rr.ReservationId IS NULL THEN NULL WHEN ISNULL(rr.LateFee, 0) > 0 THEN CONCAT(N'Late return €', FORMAT(rr.LateFee, 'N0')) ELSE N'Returned on time' END,
    CASE WHEN rr.PenaltyFee > 0 OR NULLIF(rr.PenaltyDescription, N'') IS NOT NULL THEN CONCAT(N'Penalty: ', ISNULL(NULLIF(rr.PenaltyDescription, N''), N'-'), N' €', FORMAT(rr.PenaltyFee, 'N0')) END,
    CASE WHEN rr.HadDamage = 1 OR rr.DamageFee > 0 THEN CONCAT(N'Damage: ', ISNULL(NULLIF(rr.DamageDescription, N''), N'-'), N' €', FORMAT(rr.DamageFee, 'N0')) END,
    CASE WHEN NULLIF(rr.StaffNotes, N'') IS NOT NULL THEN CONCAT(N'Notes: ', rr.StaffNotes) END,
    CASE WHEN rr.ReservationId IS NOT NULL THEN CONCAT(N'Extra costs total €', FORMAT(rr.ExtraTotal, 'N0')) END), N' · ', CASE WHEN r.Status = N'Completed' THEN N'paid in full' ELSE CONCAT(N'€', FORMAT(due.Amount, 'N0'), N' still to pay') END) END AS ReportText,
  -- latest message sent to the customer and whether they have opened it
  CASE WHEN nt.Kind IS NULL THEN N'' ELSE CONCAT(NCHAR(9993), N' CUSTOMER NOTIFIED · ', nt.Kind, N' · ', FORMAT(nt.CreatedAt, 'dd MMM HH:mm'),
    CASE WHEN nt.EmailSentAt IS NOT NULL THEN N' · email sent' ELSE N'' END,
    CASE WHEN nt.ReadAt IS NOT NULL THEN CONCAT(N' · read ', FORMAT(nt.ReadAt, 'dd MMM HH:mm')) ELSE N' · not read yet' END) END AS NotifyText
FROM rntldf.Reservations r
JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
JOIN dbo.KUser u ON u.Id = cp.UserId
JOIN rntldf.Vehicles v ON v.Id = r.VehicleId
JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
LEFT JOIN rntldf.VehicleModelColors c ON c.Id = v.ColorId
LEFT JOIN rntldf.Branches b ON b.Id = r.PickupBranchId
LEFT JOIN rntldf.ReturnReports rr ON rr.ReservationId = r.Id
OUTER APPLY (SELECT TOP 1 Status, Amount FROM rntldf.Payments
             WHERE ReservationId = r.Id AND LEFT(PaymentMethod, 15) = N'Booking deposit'
             ORDER BY CreatedAt) dep
OUTER APPLY (SELECT TOP 1 Kind, CreatedAt, ReadAt, EmailSentAt FROM rntldf.CustomerNotifications
             WHERE ReservationId = r.Id ORDER BY CreatedAt DESC) nt   -- the 40% booking deposit row
OUTER APPLY (SELECT ISNULL(SUM(Amount), 0) AS Amount FROM rntldf.Payments
             WHERE ReservationId = r.Id AND Status = N'Pending'
               AND PaymentMethod IN (N'Balance at return', N'Extra charges')) due
WHERE @isStaff = 1
  -- status categories for the staff filter
  AND (@st IS NULL
       OR (@st = N'Waiting' AND r.Status = N'Pending' AND dep.Status = N'Paid')
       OR (@st = N'AwaitingDeposit' AND r.Status = N'Pending' AND ISNULL(dep.Status, N'') <> N'Paid')
       OR (@st = N'Rejected' AND r.Status = N'Cancelled' AND r.ConfirmedAt IS NULL
           AND EXISTS (SELECT 1 FROM rntldf.StaffMembers sm2 WHERE sm2.Username = r.HandledBy))
       OR (@st = N'Cancelled' AND r.Status = N'Cancelled'
           AND NOT (r.ConfirmedAt IS NULL AND EXISTS (SELECT 1 FROM rntldf.StaffMembers sm3 WHERE sm3.Username = r.HandledBy)))
       OR (@st IN (N'Pending', N'Confirmed', N'Active', N'Returned', N'Completed') AND r.Status = @st))
  AND (@br IS NULL OR CAST(r.PickupBranchId AS nvarchar(36)) = @br)
  AND (@q IS NULL OR CAST(r.Id AS nvarchar(36)) = @q OR r.ReservationNumber LIKE N'%' + @q + N'%' OR CONCAT(u.FirstName, N' ', u.LastName) LIKE N'%' + @q + N'%'
       OR u.Username LIKE N'%' + @q + N'%' OR v.PlateNumber LIKE N'%' + @q + N'%')
-- newest activity first: booking made, deposit/final payment, confirmed, picked up, returned or cancelled
ORDER BY (SELECT MAX(x.d) FROM (VALUES (CAST(r.CreatedAt AS datetimeoffset)), (CAST(r.ConfirmedAt AS datetimeoffset)),
            (CAST(r.PickedUpAt AS datetimeoffset)), (CAST(r.ReturnedAt AS datetimeoffset)), (CAST(r.CancelledAt AS datetimeoffset)),
            ((SELECT MAX(CAST(p.PaidAt AS datetimeoffset)) FROM rntldf.Payments p WHERE p.ReservationId = r.Id))) x(d)) DESC,
         r.CreatedAt DESC


-- ============================================================
-- 3. Summary of the work waiting today
-- ============================================================
SET NOCOUNT ON;
-- Türkiye wall-clock time, the same convention the booking dates are saved in
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
DECLARE @today date = CAST(@now AS date);
DECLARE @isStaff bit = CASE WHEN EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1) THEN 1 ELSE 0 END;
-- release unpaid bookings after the 30 minute hold (BR-13)
IF @isStaff = 1
  UPDATE r SET Status = N'Cancelled', CancelledAt = SYSDATETIMEOFFSET()
  FROM rntldf.Reservations r
  WHERE r.Status = N'Pending' AND r.CreatedAt < DATEADD(MINUTE, -30, SYSDATETIMEOFFSET())
    AND NOT EXISTS (SELECT 1 FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid');

SELECT
  CASE WHEN @isStaff = 0 THEN 0 ELSE (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.Status = N'Pending'
      AND EXISTS (SELECT 1 FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND LEFT(p.PaymentMethod, 15) = N'Booking deposit' AND p.Status = N'Paid')) END AS WaitingConfirm,
  CASE WHEN @isStaff = 0 THEN 0 ELSE (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.Status = N'Confirmed' AND CAST(r.StartDate AS date) <= @today) END AS PickupsToday,
  CASE WHEN @isStaff = 0 THEN 0 ELSE (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.Status = N'Active' AND CAST(r.EndDate AS date) <= @today) END AS ReturnsToday,
  CASE WHEN @isStaff = 0 THEN 0 ELSE (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.Status = N'Returned') END AS AwaitingPayment,
  FORMAT(@now, 'dddd d MMMM yyyy') AS TodayText,
  N'NOVARO STAFF · BOOKINGS' AS TitleLine,
  CASE WHEN @isStaff = 0 THEN N'' ELSE CONCAT(
    (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.Status = N'Pending'
       AND EXISTS (SELECT 1 FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND LEFT(p.PaymentMethod, 15) = N'Booking deposit' AND p.Status = N'Paid')), N' waiting for confirmation  ·  ',
    (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.Status = N'Confirmed' AND CAST(r.StartDate AS date) <= @today), N' pickups today  ·  ',
    (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.Status = N'Active' AND CAST(r.EndDate AS date) <= @today), N' returns due  ·  ',
    (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.Status = N'Returned'), N' waiting for final payment') END AS SummaryLine
