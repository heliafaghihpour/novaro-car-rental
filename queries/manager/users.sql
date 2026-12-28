-- NOVARO Car Rental | Users and roles
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Change a user's role
-- ============================================================
SET NOCOUNT ON;
-- Manager changes a user's role (BRD Admin: "gives roles to staff")
DECLARE @newRole nvarchar(30) = LTRIM(RTRIM(ISNULL(@Role, N'')));
DECLARE @brId uniqueidentifier = (SELECT TOP 1 Id FROM rntldf.Branches WHERE Name = @Branch);
DECLARE @fullName nvarchar(200) = (SELECT TOP 1 NULLIF(LTRIM(RTRIM(CONCAT(FirstName, N' ', LastName))), N'') FROM dbo.KUser WHERE Username = @Username AND IsDeleted = 0);
DECLARE @msg nvarchar(200) = N'';
-- @Username is the account being changed, @ManagerUsername is the signed-in manager
IF NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @ManagerUsername AND IsActive = 1 AND JobTitle = N'Manager')
  SET @msg = N'Only managers can change roles.';
ELSE IF NOT EXISTS (SELECT 1 FROM dbo.KUser WHERE Username = @Username AND IsDeleted = 0)
  SET @msg = N'This account does not exist.';
ELSE IF @newRole = N'Customer'
BEGIN
  UPDATE rntldf.StaffMembers SET IsActive = 0 WHERE Username = @Username;
  SET @msg = N'Staff access removed. The account is now a customer.';
END
ELSE IF @newRole IN (N'Rental Agent', N'Manager')
BEGIN
  IF EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username)
    UPDATE rntldf.StaffMembers SET IsActive = 1, JobTitle = @newRole, BranchId = @brId, FullName = ISNULL(FullName, @fullName) WHERE Username = @Username;
  ELSE
    INSERT INTO rntldf.StaffMembers (Id, Username, FullName, BranchId, IsActive, CreatedAt, JobTitle)
    VALUES (NEWID(), @Username, @fullName, @brId, 1, SYSDATETIMEOFFSET(), @newRole);
  SET @msg = CONCAT(N'Saved: ', @newRole, CASE WHEN @brId IS NULL THEN N'' ELSE N' at ' + @Branch END, N'.');
END
ELSE SET @msg = N'Please choose a role.';
SELECT @msg AS Message;


-- ============================================================
-- 2. List and search users
-- ============================================================
SET NOCOUNT ON;
DECLARE @q nvarchar(100) = NULLIF(LTRIM(RTRIM(ISNULL(@Search, N''))), N'');
DECLARE @r nvarchar(30) = NULLIF(NULLIF(LTRIM(RTRIM(ISNULL(@Role, N''))), N''), N'All roles');
-- NOVARO users: website sign-ups plus anyone on the staff list (Kuika workspace accounts are left out)
;WITH u AS (
  SELECT u.Id, u.Username, LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))) AS FullName, u.CreatedAt,
         COALESCE(NULLIF(cp.PhoneNumber, N''), NULLIF(u.PhoneNumber, N''), N'—') AS Phone,
         s.IsActive AS StaffActive, s.JobTitle, br.Name AS BranchName,
         CASE WHEN s.IsActive = 1 AND s.JobTitle LIKE N'%Manager%' THEN N'Manager'
              WHEN s.IsActive = 1 THEN N'Rental Agent' ELSE N'Customer' END AS RoleName,
         (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.CustomerProfileId = cp.Id) AS Bookings
  FROM dbo.KUser u
  LEFT JOIN rntldf.CustomerProfiles cp ON cp.UserId = u.Id
  LEFT JOIN rntldf.StaffMembers s ON s.Username = u.Username
  LEFT JOIN rntldf.Branches br ON br.Id = s.BranchId
  WHERE u.IsDeleted = 0
    AND (s.Id IS NOT NULL OR (u.Username NOT LIKE N'%@kuika.com' AND u.Username NOT LIKE N'%@bahcesehir.edu.tr'))
)
SELECT TOP 300 Username,
       CASE WHEN FullName = N'' THEN Username ELSE FullName END AS FullName,
       Phone, RoleName,
       ISNULL(BranchName, CASE WHEN RoleName = N'Customer' THEN N'—' ELSE N'All branches' END) AS BranchName,
       FORMAT(CreatedAt, 'd MMM yyyy', 'en-US') AS JoinedText,
       CAST(Bookings AS nvarchar(10)) AS BookingsText
FROM u
WHERE (@r IS NULL OR RoleName = @r)
  AND (@q IS NULL OR Username LIKE N'%' + @q + N'%' OR FullName LIKE N'%' + @q + N'%' OR Phone LIKE N'%' + @q + N'%')
ORDER BY CASE RoleName WHEN N'Manager' THEN 0 WHEN N'Rental Agent' THEN 1 ELSE 2 END, CreatedAt DESC;


-- ============================================================
-- 3. Load one user
-- ============================================================
SET NOCOUNT ON;
-- NOVARO users: website sign-ups plus anyone on the staff list (Kuika workspace accounts are left out)
;WITH u AS (
  SELECT u.Id, u.Username, LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))) AS FullName, u.CreatedAt,
         COALESCE(NULLIF(cp.PhoneNumber, N''), NULLIF(u.PhoneNumber, N''), N'—') AS Phone,
         s.IsActive AS StaffActive, s.JobTitle, br.Name AS BranchName,
         CASE WHEN s.IsActive = 1 AND s.JobTitle LIKE N'%Manager%' THEN N'Manager'
              WHEN s.IsActive = 1 THEN N'Rental Agent' ELSE N'Customer' END AS RoleName,
         (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.CustomerProfileId = cp.Id) AS Bookings
  FROM dbo.KUser u
  LEFT JOIN rntldf.CustomerProfiles cp ON cp.UserId = u.Id
  LEFT JOIN rntldf.StaffMembers s ON s.Username = u.Username
  LEFT JOIN rntldf.Branches br ON br.Id = s.BranchId
  WHERE u.IsDeleted = 0
    AND (s.Id IS NOT NULL OR (u.Username NOT LIKE N'%@kuika.com' AND u.Username NOT LIKE N'%@bahcesehir.edu.tr'))
)
SELECT TOP 1 Username,
       CASE WHEN FullName = N'' THEN Username ELSE FullName END AS FullName,
       Phone, RoleName, ISNULL(BranchName, N'No branch') AS BranchName,
       CONCAT(N'Joined ', FORMAT(CreatedAt, 'd MMMM yyyy', 'en-US'), N'  ·  ', Bookings, N' bookings') AS InfoText
FROM u WHERE Username = @Username;


-- ============================================================
-- 4. User totals by role
-- ============================================================
SET NOCOUNT ON;
DECLARE @now datetimeoffset = TODATETIMEOFFSET(DATEADD(HOUR, 3, SYSUTCDATETIME()), 0);
-- NOVARO users: website sign-ups plus anyone on the staff list (Kuika workspace accounts are left out)
;WITH u AS (
  SELECT u.Id, u.Username, LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))) AS FullName, u.CreatedAt,
         COALESCE(NULLIF(cp.PhoneNumber, N''), NULLIF(u.PhoneNumber, N''), N'—') AS Phone,
         s.IsActive AS StaffActive, s.JobTitle, br.Name AS BranchName,
         CASE WHEN s.IsActive = 1 AND s.JobTitle LIKE N'%Manager%' THEN N'Manager'
              WHEN s.IsActive = 1 THEN N'Rental Agent' ELSE N'Customer' END AS RoleName,
         (SELECT COUNT(*) FROM rntldf.Reservations r WHERE r.CustomerProfileId = cp.Id) AS Bookings
  FROM dbo.KUser u
  LEFT JOIN rntldf.CustomerProfiles cp ON cp.UserId = u.Id
  LEFT JOIN rntldf.StaffMembers s ON s.Username = u.Username
  LEFT JOIN rntldf.Branches br ON br.Id = s.BranchId
  WHERE u.IsDeleted = 0
    AND (s.Id IS NOT NULL OR (u.Username NOT LIKE N'%@kuika.com' AND u.Username NOT LIKE N'%@bahcesehir.edu.tr'))
)
SELECT
  FORMAT(@now, 'dddd, d MMMM yyyy', 'en-US') AS TodayText,
  CAST(COUNT(*) AS nvarchar(10)) AS AllText,
  CAST(SUM(CASE WHEN RoleName = N'Customer' THEN 1 ELSE 0 END) AS nvarchar(10)) AS CustomersText,
  CAST(SUM(CASE WHEN RoleName = N'Rental Agent' THEN 1 ELSE 0 END) AS nvarchar(10)) AS StaffText,
  CAST(SUM(CASE WHEN RoleName = N'Manager' THEN 1 ELSE 0 END) AS nvarchar(10)) AS ManagersText,
  CAST(SUM(CASE WHEN CreatedAt >= DATEFROMPARTS(YEAR(@now), MONTH(@now), 1) THEN 1 ELSE 0 END) AS nvarchar(10)) AS NewText,
  CONCAT(N'joined in ', FORMAT(@now, 'MMMM', 'en-US')) AS NewSub
FROM u;


-- ============================================================
-- 5. Branches to choose from
-- ============================================================
SELECT Label FROM (SELECT N'No branch' AS Label, 0 AS SortNo UNION ALL SELECT Name, 1 FROM rntldf.Branches WHERE IsActive = 1) x ORDER BY SortNo, Label;
