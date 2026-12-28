-- NOVARO Car Rental | Support inbox
-- SQL Server (T-SQL). Names starting with @ that are not declared are inputs from the screen.


-- ============================================================
-- 1. Answer a question
-- ============================================================
DECLARE @id uniqueidentifier = TRY_CAST(@QuestionId AS uniqueidentifier);
DECLARE @a nvarchar(2000) = LTRIM(RTRIM(ISNULL(@Answer, N'')));
DECLARE @pub bit = CASE WHEN @Visibility IN (N'Private', N'false', N'False', N'0') THEN 0 ELSE 1 END;
DECLARE @msg nvarchar(300) = NULL;
DECLARE @nl nvarchar(2) = NCHAR(13) + NCHAR(10);  -- line break for the e-mail text
IF NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager') SET @msg = N'Only managers can answer questions.';
ELSE IF NOT EXISTS (SELECT 1 FROM rntldf.SupportQuestions WHERE Id = @id) SET @msg = N'This question no longer exists.';
ELSE IF LEN(@a) < 5 SET @msg = N'Please write an answer (at least 5 characters).';
IF @msg IS NULL
BEGIN
  UPDATE rntldf.SupportQuestions SET Answer = @a, AnsweredBy = @Username, AnsweredAt = SYSDATETIMEOFFSET(), IsPublic = @pub, AnswerSeenAt = NULL, ManagerSeenAt = ISNULL(ManagerSeenAt, SYSDATETIMEOFFSET()) WHERE Id = @id;
  INSERT INTO rntldf.CustomerNotifications (Username, Kind, Title, Message)
  SELECT q.Username, N'Support', N'NOVARO · Your question was answered',
         CONCAT(N'The NOVARO team answered your question "', q.Subject, N'". Open SUPPORT and look under Your questions to read it.')
  FROM rntldf.SupportQuestions q WHERE q.Id = @id AND q.Username IS NOT NULL AND LTRIM(RTRIM(q.Username)) <> N'';
  -- the answer is also e-mailed to the person who asked (their e-mail is saved with the question)
  SELECT CAST(1 AS bit) AS Success, CASE WHEN @pub = 1 THEN N'Answer saved. It now appears under Recent questions on the Support page.' ELSE N'Answer saved. The customer can see it in My questions; it is not shown publicly.' END AS Message,
    CAST(CASE WHEN q.AskerEmail LIKE N'%_@_%._%' THEN 1 ELSE 0 END AS bit) AS SendEmail,
    ISNULL(LTRIM(RTRIM(q.AskerEmail)), N'') AS EmailTo,
    CONCAT(N'NOVARO · Your question has been answered: ', q.Subject) AS EmailSubject,
    CONCAT(N'Dear ', ISNULL(NULLIF(LTRIM(RTRIM(q.AskerName)), N''), N'Customer'), N',', @nl, @nl,
           N'Thank you for contacting NOVARO Luxury Car Rental. Our team has reviewed your question and is pleased to reply.', @nl, @nl,
           N'Your question: ', q.Subject, @nl, q.Question, @nl, @nl,
           N'Our answer:', @nl, @a, @nl, @nl,
           N'You can also find this answer at any time on the SUPPORT page of the NOVARO website', CASE WHEN q.Username IS NOT NULL AND LTRIM(RTRIM(q.Username)) <> N'' THEN N', under Your questions.' ELSE N'.' END, @nl,
           N'If you need any further help, simply send us a new question - we are always happy to assist.', @nl, @nl,
           N'Kind regards,', @nl, N'The NOVARO Team', @nl, N'NOVARO Luxury Car Rental · Istanbul') AS EmailBody
  FROM rntldf.SupportQuestions q WHERE q.Id = @id;
END
ELSE SELECT CAST(0 AS bit) AS Success, @msg AS Message, CAST(0 AS bit) AS SendEmail, N'' AS EmailTo, N'' AS EmailSubject, N'' AS EmailBody;


-- ============================================================
-- 2. Delete a question
-- ============================================================
DECLARE @id uniqueidentifier = TRY_CAST(@QuestionId AS uniqueidentifier);
IF NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
  SELECT CAST(0 AS bit) AS Success, N'Only managers can delete questions.' AS Message;
ELSE
BEGIN
  DELETE FROM rntldf.SupportQuestions WHERE Id = @id;
  SELECT CAST(1 AS bit) AS Success, N'The question was deleted.' AS Message;
END


-- ============================================================
-- 3. Load one question
-- ============================================================
DECLARE @id uniqueidentifier = TRY_CAST(@QuestionId AS uniqueidentifier);
SELECT CAST(q.Id AS nvarchar(50)) AS QuestionId, q.Subject,
  CONCAT(q.AskerName, N' · ', q.AskerEmail, N' · ', FORMAT(q.AskedAt, 'dd MMM yyyy HH:mm', 'en-US')) AS AskerText,
  q.Question, ISNULL(q.Answer, N'') AS Answer,
  CASE WHEN q.IsPublic = 1 THEN N'Public' ELSE N'Private' END AS Visibility,
  CASE WHEN q.Answer IS NULL THEN N'WAITING FOR AN ANSWER' ELSE CONCAT(N'ANSWERED ', FORMAT(q.AnsweredAt, 'dd MMM yyyy', 'en-US')) END AS StatusText
FROM rntldf.SupportQuestions q WHERE q.Id = @id;


-- ============================================================
-- 4. List questions
-- ============================================================
DECLARE @f nvarchar(20) = ISNULL(NULLIF(@Filter, N''), N'Waiting');
SELECT q.Id, q.AskerName, q.AskerEmail, q.Subject, q.Question,
  ISNULL(q.Answer, N'—') AS AnswerText,
  CASE WHEN q.Answer IS NULL THEN N'Waiting' ELSE N'Answered' END AS Status,
  FORMAT(q.AskedAt, 'dd MMM yyyy · HH:mm', 'en-US') AS AskedText,
  CASE WHEN q.Username IS NULL THEN N'Visitor' ELSE N'Customer' END AS AskerType
FROM rntldf.SupportQuestions q
WHERE EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
  AND (@f = N'All' OR (@f = N'Waiting' AND q.Answer IS NULL) OR (@f = N'Answered' AND q.Answer IS NOT NULL))
ORDER BY CASE WHEN q.Answer IS NULL THEN 0 ELSE 1 END, q.AskedAt DESC;


-- ============================================================
-- 5. List reviews
-- ============================================================
SELECT r.Id, r.ReviewerName, r.Comment,
  REPLICATE(N'★', r.Rating) + REPLICATE(N'☆', 5 - r.Rating) AS StarsText,
  FORMAT(r.CreatedAt, 'dd MMM yyyy', 'en-US') AS DateText,
  CASE WHEN r.IsVisible = 1 THEN N'Visible' ELSE N'Hidden' END AS VisibleText,
  CASE WHEN r.IsVisible = 1 THEN N'HIDE' ELSE N'SHOW' END AS ToggleText,
  CAST(r.IsVisible AS int) AS IsVisible
FROM rntldf.Reviews r
WHERE EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
ORDER BY r.CreatedAt DESC;


-- ============================================================
-- 6. Show or hide a review
-- ============================================================
DECLARE @id uniqueidentifier = TRY_CAST(@ReviewId AS uniqueidentifier);
IF NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager')
  SELECT CAST(0 AS bit) AS Success, N'Only managers can hide reviews.' AS Message;
ELSE IF NOT EXISTS (SELECT 1 FROM rntldf.Reviews WHERE Id = @id)
  SELECT CAST(0 AS bit) AS Success, N'This review no longer exists.' AS Message;
ELSE
BEGIN
  UPDATE rntldf.Reviews SET IsVisible = CASE WHEN IsVisible = 1 THEN 0 ELSE 1 END WHERE Id = @id;
  SELECT CAST(1 AS bit) AS Success, CASE WHEN (SELECT IsVisible FROM rntldf.Reviews WHERE Id = @id) = 1 THEN N'The review is visible again on the Support page.' ELSE N'The review is now hidden from the Support page.' END AS Message;
END


-- ============================================================
-- 7. Load the contact details
-- ============================================================
SELECT TOP 1 Phone, Email, Hours, ISNULL(WhatsApp, N'') AS WhatsApp,
  CONCAT(N'tel:', REPLACE(Phone, N' ', N'')) AS PhoneLink,
  CONCAT(N'mailto:', Email) AS MailLink
FROM rntldf.SupportSettings WHERE Id = 1;


-- ============================================================
-- 8. Save the contact details
-- ============================================================
DECLARE @p nvarchar(50) = LTRIM(RTRIM(ISNULL(@Phone, N'')));
DECLARE @e nvarchar(200) = LOWER(LTRIM(RTRIM(ISNULL(@Email, N''))));
DECLARE @h nvarchar(150) = LTRIM(RTRIM(ISNULL(@Hours, N'')));
DECLARE @msg nvarchar(300) = NULL;
IF NOT EXISTS (SELECT 1 FROM rntldf.StaffMembers WHERE Username = @Username AND IsActive = 1 AND JobTitle = N'Manager') SET @msg = N'Only managers can change the contact details.';
ELSE IF LEN(REPLACE(REPLACE(@p, N' ', N''), N'+', N'')) < 7 OR @p LIKE N'%[^0-9 +()-]%' SET @msg = N'Please enter a valid phone number.';
ELSE IF @e NOT LIKE N'%_@_%._%' OR @e LIKE N'% %' SET @msg = N'Please enter a valid email address.';
ELSE IF LEN(@h) < 3 SET @msg = N'Please enter the opening hours.';
IF @msg IS NULL
BEGIN
  UPDATE rntldf.SupportSettings SET Phone = @p, Email = @e, Hours = @h WHERE Id = 1;
  SELECT CAST(1 AS bit) AS Success, N'Contact details saved. The Support page shows them right away.' AS Message;
END
ELSE SELECT CAST(0 AS bit) AS Success, @msg AS Message;
