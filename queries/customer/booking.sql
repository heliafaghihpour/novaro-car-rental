-- NOVARO Car Rental | Booking: price summary and reservation
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Create a reservation, protected against double booking
-- ============================================================
SET NOCOUNT ON;
DECLARE @msg nvarchar(400) = NULL;
DECLARE @resId uniqueidentifier = NULL;
DECLARE @resNo nvarchar(30) = NULL;
DECLARE @cpId uniqueidentifier = NULL;
DECLARE @phone nvarchar(50) = NULL;
DECLARE @lic nvarchar(100) = NULL;
DECLARE @licExp datetimeoffset = NULL;
DECLARE @vid uniqueidentifier = TRY_CAST(@VehicleId AS uniqueidentifier);
DECLARE @branch uniqueidentifier = NULL;
DECLARE @rate decimal(18,2) = NULL;
DECLARE @dep decimal(18,2) = NULL;
DECLARE @yr int = DATEPART(YEAR, SYSDATETIMEOFFSET());
DECLARE @seq int = NULL;
DECLARE @days int = CASE WHEN @StartDate IS NULL OR @EndDate IS NULL OR @EndDate <= @StartDate THEN 0
                         ELSE CEILING(DATEDIFF(MINUTE, @StartDate, @EndDate) / 1440.0) END;

-- 1) the signed-in customer's profile (same lookup as My Profile)
SELECT TOP 1 @cpId = cp.Id, @phone = cp.PhoneNumber, @lic = cp.LicenseNumber, @licExp = cp.LicenseExpiryDate
FROM dbo.KUser u JOIN rntldf.CustomerProfiles cp ON cp.UserId = u.Id
WHERE u.Username = @Username;


-- 2) business rules (BR-01, BR-11)
IF @days = 0
  SET @msg = N'Return date must be after the pickup date.';
ELSE IF @StartDate < DATEADD(MINUTE, -5, SYSDATETIMEOFFSET())
  SET @msg = N'The pickup time cannot be in the past.';
ELSE IF @cpId IS NULL OR ISNULL(@phone, N'') = N'' OR ISNULL(@lic, N'') = N'' OR @lic LIKE N'PENDING-%'
  SET @msg = N'Please add your phone number and driving licence in My Profile before booking.';
ELSE IF @licExp IS NULL OR @licExp < @EndDate
  SET @msg = N'Your driving licence must be valid until the return date. Please update it in My Profile.';
ELSE IF @vid IS NULL
  SET @msg = N'Please check availability again.';

-- 3) save inside one transaction so the same car cannot be booked twice at the same moment
IF @msg IS NULL
BEGIN
  BEGIN TRAN;

  -- release bookings whose deposit was not paid within 30 minutes (BR-13)
  UPDATE r SET Status = N'Cancelled'
  FROM rntldf.Reservations r
  WHERE r.Status = N'Pending'
    AND r.CreatedAt < DATEADD(MINUTE, -30, SYSDATETIMEOFFSET())
    AND NOT EXISTS (SELECT 1 FROM rntldf.Payments p WHERE p.ReservationId = r.Id AND p.Status = N'Paid');

  SELECT @branch = v.BranchId, @rate = m.DailyPrice, @dep = m.DepositAmount
  FROM rntldf.Vehicles v WITH (UPDLOCK, HOLDLOCK)
  JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
  JOIN rntldf.Branches b ON b.Id = v.BranchId AND b.IsActive = 1
  WHERE v.Id = @vid AND v.IsActive = 1 AND m.IsActive = 1
    AND v.Status NOT IN (N'Maintenance', N'Unavailable');                      -- BR-12

  IF @branch IS NULL
    SET @msg = N'Sorry, this car is no longer available. Please check availability again.';
  ELSE IF EXISTS (SELECT 1 FROM rntldf.Reservations r WITH (UPDLOCK, HOLDLOCK)
                  WHERE r.VehicleId = @vid AND r.Status IN (N'Pending', N'Confirmed', N'Active')
                    AND r.StartDate < @EndDate AND r.EndDate > @StartDate)    -- BR-02
    SET @msg = N'Sorry, this car was just booked by someone else for these dates. Please check availability again.';
  ELSE
  BEGIN
    SELECT @seq = 1 + ISNULL(MAX(TRY_CAST(RIGHT(ReservationNumber, 6) AS int)), 0)
    FROM rntldf.Reservations WITH (UPDLOCK, HOLDLOCK)
    WHERE ReservationNumber LIKE N'NV-' + CAST(@yr AS nvarchar(4)) + N'-%';
    SET @resNo = CONCAT(N'NV-', @yr, N'-', RIGHT(CONCAT(N'000000', @seq), 6));   -- BR-10
    SET @resId = NEWID();

    INSERT INTO rntldf.Reservations
      (Id, CustomerProfileId, VehicleId, PickupBranchId, ReturnBranchId, ReservationNumber,
       StartDate, EndDate, Status, DailyRate, TotalPrice, DepositAmount, Notes, CreatedAt)
    VALUES
      (@resId, @cpId, @vid, @branch, @branch, @resNo,                            -- BR-05 return = pickup
       @StartDate, @EndDate, N'Pending', @rate, @rate * @days, ROUND(@rate * @days * 0.40, 2), -- BR-08 / BR-09: 40% booking deposit
       NULLIF(LTRIM(RTRIM(ISNULL(@Notes, N''))), N''), SYSDATETIMEOFFSET());

    -- payment plan: 40% booking deposit now (card), 60% balance when the car is returned
    INSERT INTO rntldf.Payments (Id, ReservationId, Amount, PaymentMethod, Status, TransactionReference, PaidAt, CreatedAt)
    VALUES (NEWID(), @resId, ROUND(@rate * @days * 0.40, 2), N'Booking deposit', N'Pending', NULL, NULL, SYSDATETIMEOFFSET());
    INSERT INTO rntldf.Payments (Id, ReservationId, Amount, PaymentMethod, Status, TransactionReference, PaidAt, CreatedAt)
    VALUES (NEWID(), @resId, @rate * @days - ROUND(@rate * @days * 0.40, 2), N'Balance at return', N'Pending', NULL, NULL, DATEADD(SECOND, 1, SYSDATETIMEOFFSET()));
  END

  IF @msg IS NULL COMMIT TRAN; ELSE ROLLBACK TRAN;
END

-- 4) answer for the screen
SELECT CAST(CASE WHEN @msg IS NULL AND @resId IS NOT NULL THEN 1 ELSE 0 END AS bit) AS Success,
       CAST(@resId AS nvarchar(36)) AS ReservationId,
       @resNo AS ReservationNumber,
       ISNULL(@msg, CONCAT(N'Reservation ', @resNo, N' received.')) AS Message;


-- ============================================================
-- 2. Price summary before booking
-- ============================================================
DECLARE @days int = CASE WHEN @StartDate IS NULL OR @EndDate IS NULL OR @EndDate <= @StartDate THEN 0
                         ELSE CEILING(DATEDIFF(MINUTE, @StartDate, @EndDate) / 1440.0) END;

SELECT TOP 1
  CAST(v.Id AS nvarchar(36)) AS VehicleId,
  m.SortOrder AS ModelNo,
  m.Brand, m.Model,
  m.Brand + N' ' + m.Model AS CarName,
  m.BrandLogoUrl,
  col.ColorName,
  COALESCE(NULLIF(col.CutoutImage, N''), NULLIF(col.FrontImageUrl, N''), m.FleetCardImageUrl) AS CarImage,
  CAST(b.Id AS nvarchar(36)) AS BranchId,
  b.Name AS BranchName, b.Address AS BranchAddress, ISNULL(b.PhoneNumber, N'') AS BranchPhone,
  FORMAT(@StartDate, 'ddd d MMM yyyy, HH:mm') AS PickupText,
  FORMAT(@EndDate, 'ddd d MMM yyyy, HH:mm') AS ReturnText,
  CONCAT(N'Pickup: ', FORMAT(@StartDate, 'ddd d MMM yyyy, HH:mm')) AS PickupLine,
  CONCAT(N'Return: ', FORMAT(@EndDate, 'ddd d MMM yyyy, HH:mm'), N' (same branch)') AS ReturnLine,
  CONCAT(N'Colour: ', col.ColorName) AS ColourLine,
  CONCAT(@days, CASE WHEN @days = 1 THEN N' day' ELSE N' days' END, N' × €', FORMAT(m.DailyPrice, 'N0'), N' / day') AS RentalLine,
  CONCAT(N'Pay now: €', FORMAT(ROUND(m.DailyPrice * @days * 0.40, 2), 'N0'), N' booking deposit (40', NCHAR(37), N' of the total)') AS DepositLine,
  CONCAT(N'Pay at return: €', FORMAT(m.DailyPrice * @days - ROUND(m.DailyPrice * @days * 0.40, 2), 'N0'), N' + any damage, fines or penalties') AS BalanceLine,
  ROUND(m.DailyPrice * @days * 0.40, 2) AS DepositNow,
  CONCAT(N'€', FORMAT(ROUND(m.DailyPrice * @days * 0.40, 2), 'N0')) AS DepositNowText,
  CONCAT(b.Name, N' · ', b.Address) AS BranchLine,
  CONCAT(N'Branch phone: ', ISNULL(b.PhoneNumber, N'-')) AS PhoneLine,
  @days AS Days,
  CONCAT(@days, CASE WHEN @days = 1 THEN N' day' ELSE N' days' END) AS DaysText,
  m.DailyPrice,
  m.DailyPrice * @days AS TotalPrice,
  CONCAT(N'€', FORMAT(m.DailyPrice, 'N0'), N' / day') AS DailyText,
  CONCAT(N'€', FORMAT(m.DailyPrice * @days, 'N0')) AS TotalText,
  CONCAT(N'€', FORMAT(ROUND(m.DailyPrice * @days * 0.40, 2), 'N0')) AS DepositText,
  CAST(CASE WHEN p.Id IS NOT NULL AND ISNULL(p.PhoneNumber, N'') <> N''
             AND ISNULL(p.LicenseNumber, N'') <> N'' AND p.LicenseNumber NOT LIKE N'PENDING-%' AND p.LicenseExpiryDate >= @EndDate
            THEN 1 ELSE 0 END AS bit) AS ProfileReady,
  CASE WHEN p.Id IS NULL OR ISNULL(p.PhoneNumber, N'') = N'' OR ISNULL(p.LicenseNumber, N'') = N'' OR p.LicenseNumber LIKE N'PENDING-%'
         THEN N'Please add your phone number and driving licence in My Profile before booking.'
       WHEN p.LicenseExpiryDate IS NULL OR p.LicenseExpiryDate < @EndDate
         THEN N'Your driving licence must be valid until the return date. Please update it in My Profile.'
       ELSE N'' END AS ProfileMessage
FROM rntldf.Vehicles v
JOIN rntldf.VehicleModels m ON m.Id = v.VehicleModelId
JOIN rntldf.VehicleModelColors col ON col.Id = v.ColorId
JOIN rntldf.Branches b ON b.Id = v.BranchId
OUTER APPLY (SELECT TOP 1 cp.Id, cp.PhoneNumber, cp.LicenseNumber, cp.LicenseExpiryDate
             FROM dbo.KUser u JOIN rntldf.CustomerProfiles cp ON cp.UserId = u.Id
             WHERE u.Username = @Username) p
WHERE CAST(v.Id AS nvarchar(36)) = @VehicleId
