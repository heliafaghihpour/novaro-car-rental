-- NOVARO Car Rental | Staff access and menu
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Check whether the user is staff or a manager
-- ============================================================
SELECT CAST(CASE WHEN s.Id IS NULL THEN 0 ELSE 1 END AS bit) AS IsStaff,
       -- BRD 'Admin' role, shown as Manager: active staff whose job title contains Manager
       CAST(CASE WHEN s.Id IS NOT NULL AND s.JobTitle LIKE N'%Manager%' THEN 1 ELSE 0 END AS bit) AS IsManager,
       CONCAT(COALESCE(NULLIF(s.FullName, N''), NULLIF(LTRIM(RTRIM(CONCAT(u.FirstName, N' ', u.LastName))), N''), N''),
              CASE WHEN NULLIF(s.JobTitle, N'') IS NULL THEN N'' ELSE N' · ' + s.JobTitle END) AS StaffName,
       ISNULL(s.JobTitle, N'') AS StaffRole,
       CASE WHEN s.Id IS NULL THEN N'This page is only for NOVARO staff.' ELSE N'' END AS Message
FROM (SELECT 1 AS x) d
LEFT JOIN rntldf.StaffMembers s ON s.Username = @Username AND s.IsActive = 1
LEFT JOIN dbo.KUser u ON u.Username = @Username


-- ============================================================
-- 2. Number of waiting questions, for the menu
-- ============================================================
DECLARE @c int = 0;
IF EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username=@Username AND IsActive=1 AND JobTitle=N'Manager')
  SELECT @c = COUNT(*) FROM rntldf.SupportQuestions WHERE Answer IS NULL OR LTRIM(RTRIM(Answer)) = N'';
SELECT @c AS WaitingCount,
       CASE WHEN @c > 0 THEN CAST(@c AS nvarchar(10)) ELSE N'' END AS BadgeText,
       CAST(CASE WHEN @c > 0 THEN 1 ELSE 0 END AS bit) AS HasWaiting,
       CASE WHEN @c > 0 THEN N'Support inbox  🔴 ' + CAST(@c AS nvarchar(10)) ELSE N'Support inbox' END AS MenuText;
