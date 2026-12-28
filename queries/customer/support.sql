-- NOVARO Car Rental | Support: questions and reviews
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Ask a question
-- ============================================================
DECLARE @n nvarchar(100) = LTRIM(RTRIM(ISNULL(@Name, N'')));
DECLARE @e nvarchar(200) = LOWER(LTRIM(RTRIM(ISNULL(@Email, N''))));
DECLARE @s nvarchar(150) = LTRIM(RTRIM(ISNULL(@Subject, N'')));
DECLARE @q nvarchar(1500) = LTRIM(RTRIM(ISNULL(@Question, N'')));
DECLARE @u nvarchar(200) = NULLIF(LTRIM(RTRIM(ISNULL(@Username, N''))), N'');
DECLARE @msg nvarchar(300) = NULL;
IF @u IS NULL SET @msg = N'Please sign in to ask a question. Use SIGN IN at the top of the page.';
ELSE IF LEN(@n) < 2 SET @msg = N'Please enter your name.';
ELSE IF @e NOT LIKE N'%_@_%._%' OR @e LIKE N'% %' SET @msg = N'Please enter a valid email address so we can reply.';
ELSE IF LEN(@s) < 3 SET @msg = N'Please add a short subject.';
ELSE IF LEN(@q) < 10 SET @msg = N'Please write your question (at least 10 characters).';
ELSE IF EXISTS (SELECT 1 FROM rntldf.SupportQuestions WHERE AskerEmail = @e AND Question = @q AND AskedAt > DATEADD(minute, -10, SYSDATETIMEOFFSET())) SET @msg = N'We already received this question. We will reply soon.';
IF @msg IS NULL
BEGIN
  INSERT INTO rntldf.SupportQuestions (AskerName, AskerEmail, Username, Subject, Question) VALUES (@n, @e, @u, @s, @q);
  SELECT CAST(1 AS bit) AS Success, N'Thank you! Your question was sent. The NOVARO team usually replies within 24 hours.' AS Message;
END
ELSE SELECT CAST(0 AS bit) AS Success, @msg AS Message;


-- ============================================================
-- 2. Leave a review
-- ============================================================
DECLARE @n nvarchar(100) = LTRIM(RTRIM(ISNULL(@Name, N'')));
DECLARE @c nvarchar(1000) = LTRIM(RTRIM(ISNULL(@Comment, N'')));
DECLARE @r int = TRY_CAST(@Rating AS int);
DECLARE @u nvarchar(200) = NULLIF(LTRIM(RTRIM(ISNULL(@Username, N''))), N'');
DECLARE @msg nvarchar(300) = NULL;
IF @u IS NULL OR @u = N'website' SET @msg = N'Please sign in to post a review. Use SIGN IN at the top of the page.';
ELSE IF LEN(@n) < 2 SET @msg = N'Please enter your name.';
ELSE IF @r IS NULL OR @r < 1 OR @r > 5 SET @msg = N'Please choose a star rating.';
ELSE IF LEN(@c) < 10 SET @msg = N'Please write a short comment (at least 10 characters).';
ELSE IF EXISTS (SELECT 1 FROM rntldf.Reviews WHERE ReviewerName = @n AND Comment = @c) SET @msg = N'This comment was already posted.';
IF @msg IS NULL
BEGIN
  INSERT INTO rntldf.Reviews (ReviewerName, Username, Rating, Comment) VALUES (@n, @u, @r, @c);
  SELECT CAST(1 AS bit) AS Success, N'Thank you for sharing your experience with NOVARO!' AS Message;
END
ELSE SELECT CAST(0 AS bit) AS Success, @msg AS Message;


-- ============================================================
-- 3. Latest published answers
-- ============================================================
SELECT TOP 6 q.Id, q.Subject, q.Question, q.Answer,
  LEFT(q.AskerName, CHARINDEX(N' ', q.AskerName + N' ') - 1) AS AskerFirst,
  CONCAT(LEFT(q.AskerName, CHARINDEX(N' ', q.AskerName + N' ') - 1), N' asked · ', FORMAT(q.AskedAt, 'dd MMM yyyy', 'en-US')) AS AskedText
FROM rntldf.SupportQuestions q
WHERE q.Answer IS NOT NULL AND q.IsPublic = 1
ORDER BY q.AnsweredAt DESC;


-- ============================================================
-- 4. Average rating
-- ============================================================
DECLARE @avg decimal(4,2) = (SELECT AVG(CAST(Rating AS decimal(4,2))) FROM rntldf.Reviews WHERE IsVisible = 1);
DECLARE @cnt int = (SELECT COUNT(*) FROM rntldf.Reviews WHERE IsVisible = 1);
SELECT FORMAT(ISNULL(@avg, 0), '0.0', 'en-US') AS AvgText,
  REPLICATE(N'★', CAST(ROUND(ISNULL(@avg, 0), 0) AS int)) + REPLICATE(N'☆', 5 - CAST(ROUND(ISNULL(@avg, 0), 0) AS int)) AS StarsText,
  CONCAT(N'Based on ', @cnt, CASE WHEN @cnt = 1 THEN N' review' ELSE N' reviews' END) AS CountText,
  CAST(@cnt AS nvarchar(10)) AS ReviewCount;


-- ============================================================
-- 5. Latest reviews
-- ============================================================
SELECT TOP 6 r.Id, r.ReviewerName, r.Comment,
  REPLICATE(N'★', r.Rating) + REPLICATE(N'☆', 5 - r.Rating) AS StarsText,
  FORMAT(r.CreatedAt, 'dd MMM yyyy', 'en-US') AS DateText
FROM rntldf.Reviews r WHERE r.IsVisible = 1 ORDER BY r.CreatedAt DESC;


-- ============================================================
-- 6. Mark answers as seen
-- ============================================================
DECLARE @u nvarchar(200) = LOWER(NULLIF(LTRIM(RTRIM(ISNULL(@Username, N''))), N''));
UPDATE rntldf.SupportQuestions SET AnswerSeenAt = SYSDATETIMEOFFSET()
WHERE @u IS NOT NULL AND Answer IS NOT NULL AND AnswerSeenAt IS NULL AND (LOWER(Username) = @u OR AskerEmail = @u);
SELECT CAST(1 AS bit) AS Success;
