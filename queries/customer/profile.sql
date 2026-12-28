-- NOVARO Car Rental | Profile
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Load the profile
-- ============================================================
SELECT TOP 1
  u.Id AS UserId,
  u.FirstName,
  u.LastName,
  LTRIM(RTRIM(CONCAT(u.FirstName, ' ', u.LastName))) AS FullName,
  u.Username AS Email,
  cp.PhoneNumber,
  cp.Address,
  cp.City,
  cp.DateOfBirth,
  CASE WHEN cp.LicenseNumber LIKE 'PENDING-%' THEN NULL ELSE cp.LicenseNumber END AS LicenseNumber,
  cp.LicenseExpiryDate,
  cp.ProfileImageUrl,
  ISNULL(cp.IsVerified, 0) AS IsVerified
FROM dbo.KUser u
LEFT JOIN rntldf.CustomerProfiles cp ON cp.UserId = u.Id
WHERE u.Username = @Username


-- ============================================================
-- 2. Save the profile
-- ============================================================
DECLARE @uid UNIQUEIDENTIFIER = (SELECT TOP 1 Id FROM dbo.KUser WHERE Username = @Username);

IF @uid IS NOT NULL
BEGIN
  UPDATE dbo.KUser
  SET FirstName = @FirstName,
      LastName = @LastName
  WHERE Id = @uid;

  IF EXISTS (SELECT 1 FROM rntldf.CustomerProfiles WHERE UserId = @uid)
    UPDATE rntldf.CustomerProfiles
    SET PhoneNumber = ISNULL(@PhoneNumber, ''),
        Address = @Address,
        City = @City,
        DateOfBirth = @DateOfBirth,
        LicenseNumber = ISNULL(NULLIF(@LicenseNumber, ''), 'PENDING-' + CONVERT(NVARCHAR(36), @uid)),
        LicenseExpiryDate = ISNULL(@LicenseExpiryDate, LicenseExpiryDate),
        ProfileImageUrl = ISNULL(@ProfileImageUrl, ProfileImageUrl)
    WHERE UserId = @uid;
  ELSE
    INSERT INTO rntldf.CustomerProfiles
      (Id, UserId, PhoneNumber, Address, City, DateOfBirth, LicenseNumber, LicenseExpiryDate, ProfileImageUrl, IsVerified)
    VALUES
      (NEWID(), @uid, ISNULL(@PhoneNumber, ''), @Address, @City, @DateOfBirth, ISNULL(NULLIF(@LicenseNumber, ''), 'PENDING-' + CONVERT(NVARCHAR(36), @uid)), ISNULL(@LicenseExpiryDate, SYSDATETIMEOFFSET()), @ProfileImageUrl, 0);
END

SELECT CAST(CASE WHEN @uid IS NULL THEN 0 ELSE 1 END AS BIT) AS Saved;


-- ============================================================
-- 3. Questions asked by this customer, with answers
-- ============================================================
DECLARE @u nvarchar(200) = LOWER(LTRIM(RTRIM(ISNULL(@Username, N''))));
SELECT q.Id, q.Subject, q.Question,
  ISNULL(q.Answer, N'Waiting for an answer from the NOVARO team.') AS AnswerText,
  CASE WHEN q.Answer IS NULL THEN N'WAITING' ELSE N'ANSWERED' END AS StatusText,
  CASE WHEN q.Answer IS NULL THEN 0 ELSE 1 END AS IsAnswered,
  CASE WHEN q.Answer IS NOT NULL AND q.AnswerSeenAt IS NULL THEN N'●  NEW ANSWER' ELSE N'' END AS NewTag,
  CAST(CASE WHEN q.Answer IS NOT NULL AND q.AnswerSeenAt IS NULL THEN 1 ELSE 0 END AS bit) AS IsNew,
  CONCAT(N'Asked ', FORMAT(q.AskedAt, 'dd MMM yyyy', 'en-US'),
    CASE WHEN q.AnsweredAt IS NULL THEN N'' ELSE CONCAT(N' · answered ', FORMAT(q.AnsweredAt, 'dd MMM yyyy', 'en-US')) END) AS DateText
FROM rntldf.SupportQuestions q
WHERE @u <> N'' AND (LOWER(q.Username) = @u OR q.AskerEmail = @u)
ORDER BY q.AskedAt DESC;
