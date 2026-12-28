-- NOVARO Car Rental | My bookings: list, cancel and notifications
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. List the bookings of the signed-in customer
-- ============================================================
SET NOCOUNT ON;
SELECT TOP 100
  CAST(r.Id AS nvarchar(36)) AS ReservationId,
  r.ReservationNumber,
  CONCAT(m.Brand, N' ', m.Model) AS CarName,
  COALESCE(NULLIF(c.CutoutImage, N''), NULLIF(c.FrontImageUrl, N''), m.FleetCardImageUrl) AS CarImage,
  ISNULL(c.ColorName, N'') AS ColorName,
  ISNULL(b.Name, N'') AS BranchName,
  CONCAT(FORMAT(r.StartDate, 'd MMM yyyy, HH:mm'), N'  →  ', FORMAT(r.EndDate, 'd MMM yyyy, HH:mm')) AS PeriodText,
  CONCAT(CAST(CEILING(DATEDIFF(MINUTE, r.StartDate, r.EndDate) / 1440.0) AS int), CASE WHEN CEILING(DATEDIFF(MINUTE, r.StartDate, r.EndDate) / 1440.0) = 1 THEN N' day · €' ELSE N' days · €' END, FORMAT(r.TotalPrice, 'N0')) AS TotalText,
  r.Status,
  CASE
    WHEN r.Status = N'Pending' AND dep.Status = N'Paid' THEN N'Waiting for confirmation'
    WHEN r.Status = N'Pending' THEN N'Deposit not paid'
    WHEN r.Status = N'Confirmed' THEN NCHAR(9989) + N' Confirmed'
    WHEN r.Status = N'Cancelled' AND r.HandledBy = u.Username THEN N'Cancelled by you'
    WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL AND r.ConfirmedAt IS NULL THEN NCHAR(9940) + N' Rejected'
    WHEN r.Status = N'Active' THEN N'On the road'
    WHEN r.Status = N'Returned' THEN N'Payment required'
    WHEN r.Status = N'Completed' THEN N'Completed'
    WHEN r.Status = N'Cancelled' THEN N'Cancelled'
    ELSE r.Status END AS StatusLabel,
  CASE
    WHEN r.Status = N'Pending' AND dep.Status = N'Paid' THEN N'Deposit paid. NOVARO will confirm your booking shortly.'
    WHEN r.Status = N'Pending' THEN N'Please pay the 40% deposit within 30 minutes of booking.'
    WHEN r.Status = N'Confirmed' THEN N'Your booking is confirmed. We look forward to seeing you.'
    WHEN r.Status = N'Active' THEN N'Enjoy your drive.'
    WHEN r.Status = N'Returned' THEN CONCAT(N'Thank you for returning the car. Please pay the remaining amount of €', FORMAT(due.Amount, 'N2'), N'.', CASE WHEN rr.ReservationId IS NOT NULL THEN CONCAT(N' Return report: ', CONCAT_WS(N' · ',
    CASE WHEN rr.ReservationId IS NULL THEN NULL WHEN ISNULL(rr.LateFee, 0) > 0 THEN CONCAT(N'Late return €', FORMAT(rr.LateFee, 'N0')) ELSE N'Returned on time' END,
    CASE WHEN rr.PenaltyFee > 0 OR NULLIF(rr.PenaltyDescription, N'') IS NOT NULL THEN CONCAT(N'Penalty: ', ISNULL(NULLIF(rr.PenaltyDescription, N''), N'-'), N' €', FORMAT(rr.PenaltyFee, 'N0')) END,
    CASE WHEN rr.HadDamage = 1 OR rr.DamageFee > 0 THEN CONCAT(N'Damage: ', ISNULL(NULLIF(rr.DamageDescription, N''), N'-'), N' €', FORMAT(rr.DamageFee, 'N0')) END,
    CASE WHEN NULLIF(rr.StaffNotes, N'') IS NOT NULL THEN CONCAT(N'Notes: ', rr.StaffNotes) END,
    CASE WHEN rr.ReservationId IS NOT NULL THEN CONCAT(N'Extra costs total €', FORMAT(rr.ExtraTotal, 'N0')) END), N'.') END)
    WHEN r.Status = N'Completed' THEN CONCAT(N'Paid in full. Thank you for driving with NOVARO.', CASE WHEN rr.ReservationId IS NOT NULL THEN CONCAT(N' You paid for: ', CONCAT_WS(N' · ',
    CASE WHEN rr.ReservationId IS NULL THEN NULL WHEN ISNULL(rr.LateFee, 0) > 0 THEN CONCAT(N'Late return €', FORMAT(rr.LateFee, 'N0')) ELSE N'Returned on time' END,
    CASE WHEN rr.PenaltyFee > 0 OR NULLIF(rr.PenaltyDescription, N'') IS NOT NULL THEN CONCAT(N'Penalty: ', ISNULL(NULLIF(rr.PenaltyDescription, N''), N'-'), N' €', FORMAT(rr.PenaltyFee, 'N0')) END,
    CASE WHEN rr.HadDamage = 1 OR rr.DamageFee > 0 THEN CONCAT(N'Damage: ', ISNULL(NULLIF(rr.DamageDescription, N''), N'-'), N' €', FORMAT(rr.DamageFee, 'N0')) END,
    CASE WHEN NULLIF(rr.StaffNotes, N'') IS NOT NULL THEN CONCAT(N'Notes: ', rr.StaffNotes) END,
    CASE WHEN rr.ReservationId IS NOT NULL THEN CONCAT(N'Extra costs total €', FORMAT(rr.ExtraTotal, 'N0')) END), N'.') END)
    WHEN r.Status = N'Cancelled' AND r.HandledBy = u.Username THEN CASE WHEN dep.Status = N'Refunded' THEN CONCAT(N'You cancelled this booking. Your deposit of €', FORMAT(dep.Amount, 'N2'), N' has been refunded.') ELSE N'You cancelled this booking.' END
    WHEN r.Status = N'Cancelled' AND r.HandledBy IS NOT NULL AND r.ConfirmedAt IS NULL THEN CASE WHEN dep.Status = N'Refunded' THEN N'Sorry, NOVARO could not accept this booking. Your deposit has been refunded.' ELSE N'Sorry, NOVARO could not accept this booking.' END
    WHEN r.Status = N'Cancelled' AND (dep.Status IS NULL OR dep.Status NOT IN (N'Paid', N'Refunded')) THEN N'This booking was cancelled because the deposit was not paid within 30 minutes.'
    WHEN r.Status = N'Cancelled' THEN N'This booking has been cancelled.'
    ELSE N'' END AS StatusMessage,
  CASE WHEN r.Status = N'Returned' THEN CONCAT(N'€', FORMAT(due.Amount, 'N2'), N' to pay') ELSE N'' END AS AmountDueText,
  CAST(CASE WHEN r.Status = N'Returned' THEN 1 ELSE 0 END AS bit) AS NeedsFinalPayment,
  -- customers may cancel their own booking while it is still Pending (deposit is refunded)
  CAST(CASE WHEN r.Status = N'Pending' THEN 1 ELSE 0 END AS bit) AS CanCancel,
  CAST(CASE WHEN r.Status IN (N'Returned', N'Completed') AND EXISTS (SELECT 1 FROM rntldf.ReturnReports x WHERE x.ReservationId = r.Id) THEN 1 ELSE 0 END AS bit) AS HasReport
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
             ORDER BY CreatedAt) dep   -- the 40% booking deposit row
OUTER APPLY (SELECT ISNULL(SUM(Amount), 0) AS Amount FROM rntldf.Payments
             WHERE ReservationId = r.Id AND Status = N'Pending'
               AND PaymentMethod IN (N'Balance at return', N'Extra charges')) due
WHERE u.Username = @Username
ORDER BY r.CreatedAt DESC


-- ============================================================
-- 2. Cancel a pending booking and refund the deposit
-- ============================================================
SET NOCOUNT ON;
SET XACT_ABORT ON;
-- a customer cancels their own booking while it is still Pending; a paid deposit is refunded (BR-14: own bookings only)
DECLARE @rid uniqueidentifier = TRY_CAST(@ReservationId AS uniqueidentifier);
DECLARE @status nvarchar(30) = NULL;
DECLARE @resNo nvarchar(30) = NULL;
DECLARE @depPaid bit = 0;
DECLARE @depAmt decimal(18,2) = 0;
DECLARE @msg nvarchar(400) = NULL;
DECLARE @done bit = 0;

BEGIN TRAN;
SELECT @status = r.Status, @resNo = r.ReservationNumber,
       @depPaid = CASE WHEN EXISTS (SELECT 1 FROM rntldf.Payments p WHERE p.ReservationId = r.Id
                                    AND LEFT(p.PaymentMethod, 15) = N'Booking deposit' AND p.Status = N'Paid') THEN 1 ELSE 0 END,
       @depAmt = ISNULL((SELECT TOP 1 p2.Amount FROM rntldf.Payments p2 WHERE p2.ReservationId = r.Id
                         AND LEFT(p2.PaymentMethod, 15) = N'Booking deposit' ORDER BY p2.CreatedAt), 0)
FROM rntldf.Reservations r WITH (UPDLOCK, HOLDLOCK)
JOIN rntldf.CustomerProfiles cp ON cp.Id = r.CustomerProfileId
JOIN dbo.KUser u ON u.Id = cp.UserId
WHERE r.Id = @rid AND u.Username = @Username;

IF @status IS NULL
  SET @msg = N'Booking not found.';
ELSE IF @status <> N'Pending'
  SET @msg = CASE WHEN @status = N'Cancelled' THEN N'This booking is already cancelled.'
                  ELSE N'Only bookings that are still Pending can be cancelled online. Please contact your NOVARO branch.' END;
ELSE
BEGIN
  UPDATE rntldf.Reservations SET Status = N'Cancelled', CancelledAt = SYSDATETIMEOFFSET(), HandledBy = @Username WHERE Id = @rid;
  UPDATE rntldf.Payments SET Status = N'Refunded' WHERE ReservationId = @rid AND Status = N'Paid';
  UPDATE rntldf.Payments SET Status = N'Cancelled' WHERE ReservationId = @rid AND Status = N'Pending';
  SET @done = 1;
  SET @msg = CONCAT(N'Booking ', @resNo, N' is cancelled.',
                    CASE WHEN @depPaid = 1 THEN CONCAT(N' Your deposit of €', FORMAT(@depAmt, 'N2'), N' will be refunded.') ELSE N'' END);
END
IF @done = 1 COMMIT TRAN; ELSE ROLLBACK TRAN;

SELECT @done AS Success, ISNULL(@msg, N'') AS Message;


-- ============================================================
-- 3. Unread notifications for the pop-up
-- ============================================================
SET NOCOUNT ON;
-- unread notifications of the signed-in customer, newest first, for the pop-up
DECLARE @cnt int = (SELECT COUNT(*) FROM rntldf.CustomerNotifications WHERE Username = @Username AND ReadAt IS NULL);
SELECT
  @cnt AS UnreadCount,
  CAST(CASE WHEN @cnt > 0 THEN 1 ELSE 0 END AS bit) AS HasUnread,
  CASE WHEN @cnt = 0 THEN N'No new messages' WHEN @cnt = 1 THEN N'You have 1 new message from NOVARO' ELSE CONCAT(N'You have ', @cnt, N' new messages from NOVARO') END AS HeaderText,
  ISNULL(MAX(CASE WHEN n.rn = 1 THEN CONCAT(n.Icon, N' ', REPLACE(n.Title, N'NOVARO · ', N'')) END), N'') AS Msg1Title,
  ISNULL(MAX(CASE WHEN n.rn = 1 THEN CONCAT(n.Message, N'  (', n.WhenText, N')') END), N'') AS Msg1Text,
  ISNULL(MAX(CASE WHEN n.rn = 2 THEN CONCAT(n.Icon, N' ', REPLACE(n.Title, N'NOVARO · ', N'')) END), N'') AS Msg2Title,
  ISNULL(MAX(CASE WHEN n.rn = 2 THEN CONCAT(n.Message, N'  (', n.WhenText, N')') END), N'') AS Msg2Text,
  ISNULL(MAX(CASE WHEN n.rn = 3 THEN CONCAT(n.Icon, N' ', REPLACE(n.Title, N'NOVARO · ', N'')) END), N'') AS Msg3Title,
  ISNULL(MAX(CASE WHEN n.rn = 3 THEN CONCAT(n.Message, N'  (', n.WhenText, N')') END), N'') AS Msg3Text,
  CASE WHEN @cnt > 3 THEN CONCAT(N'+ ', @cnt - 3, N' older message(s). All details are in MY BOOKINGS.') ELSE N'' END AS MoreText,
  CAST(ISNULL(MAX(CASE WHEN n.Kind = N'Bill' THEN 1 ELSE 0 END), 0) AS bit) AS HasBill
FROM (SELECT TOP 3 x.Kind, x.Title, x.Message,
             CASE x.Kind WHEN N'Confirmed' THEN NCHAR(9989) WHEN N'Rejected' THEN NCHAR(9940) WHEN N'Cancelled' THEN NCHAR(10006) WHEN N'Bill' THEN NCHAR(55358) + NCHAR(56830) WHEN N'Completed' THEN NCHAR(55357) + NCHAR(57314) WHEN N'Support' THEN NCHAR(55357) + NCHAR(56492) ELSE NCHAR(8226) END AS Icon,
             FORMAT(DATEADD(HOUR, 3, CAST(x.CreatedAt AS datetime2)), 'd MMM yyyy, HH:mm') AS WhenText,
             ROW_NUMBER() OVER (ORDER BY x.CreatedAt DESC) AS rn
      FROM rntldf.CustomerNotifications x
      WHERE x.Username = @Username AND x.ReadAt IS NULL
      ORDER BY x.CreatedAt DESC) n


-- ============================================================
-- 4. Mark notifications as read
-- ============================================================
SET NOCOUNT ON;
-- the customer closed the pop-up: mark all their messages as read
UPDATE rntldf.CustomerNotifications SET ReadAt = SYSDATETIMEOFFSET()
WHERE Username = @Username AND ReadAt IS NULL;
SELECT @@ROWCOUNT AS MarkedRead


-- ============================================================
-- 5. Unread notifications as one short message, then mark them as read
-- ============================================================
SET NOCOUNT ON;
DECLARE @u nvarchar(200) = NULLIF(LTRIM(RTRIM(ISNULL(@Username, N''))), N'');
DECLARE @n TABLE (Id uniqueidentifier, Title nvarchar(400), Message nvarchar(2000), CreatedAt datetimeoffset);
INSERT INTO @n SELECT Id, REPLACE(Title, N'NOVARO · ', N''), Message, CreatedAt FROM rntldf.CustomerNotifications WHERE @u IS NOT NULL AND Username = @u AND ReadAt IS NULL;
DECLARE @c int = (SELECT COUNT(*) FROM @n);
DECLARE @txt nvarchar(2000) = N'';
IF @c = 1 SELECT @txt = CONCAT(NCHAR(55357) + NCHAR(56596), N' ', Title, N' — ', Message) FROM @n;
IF @c > 1 SELECT @txt = CONCAT(NCHAR(55357) + NCHAR(56596), N' You have ', @c, N' new messages from NOVARO: ', (SELECT STRING_AGG(Title, N'  ·  ') WITHIN GROUP (ORDER BY CreatedAt DESC) FROM @n));
UPDATE rntldf.CustomerNotifications SET ReadAt = SYSDATETIMEOFFSET() WHERE Id IN (SELECT Id FROM @n);
SELECT @c AS ToastCount, CAST(CASE WHEN @c > 0 THEN 1 ELSE 0 END AS bit) AS HasToast, @txt AS ToastText;
