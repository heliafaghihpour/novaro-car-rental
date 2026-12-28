-- NOVARO Car Rental | Table designs
-- Written from the schema in the Kuika export, which covers 7 of the 16 tables
-- the queries use. Columns that refer to a table outside this file have no
-- foreign key here. dbo.KUser is Kuika's own user table.

CREATE SCHEMA rntldf;
GO

CREATE TABLE rntldf.Branches (
    Id                   uniqueidentifier   NOT NULL DEFAULT NEWID() PRIMARY KEY,
    Address              nvarchar(250)      NOT NULL,
    City                 nvarchar(80)       NOT NULL,
    IsActive             bit                NOT NULL DEFAULT 1,
    Name                 nvarchar(100)      NOT NULL UNIQUE,
    PhoneNumber          nvarchar(30)       NULL
);
GO

CREATE TABLE rntldf.VehicleCategories (
    Id                   uniqueidentifier   NOT NULL DEFAULT NEWID() PRIMARY KEY,
    BaseDailyPrice       decimal(18,2)      NOT NULL DEFAULT 0,
    DepositAmount        decimal(18,2)      NOT NULL DEFAULT 0,
    Description          nvarchar(250)      NULL,
    IsActive             bit                NOT NULL DEFAULT 1,
    Name                 nvarchar(60)       NOT NULL UNIQUE
);
GO

CREATE TABLE rntldf.CustomerProfiles (
    Id                   uniqueidentifier   NOT NULL DEFAULT NEWID() PRIMARY KEY,
    Address              nvarchar(250)      NULL,
    City                 nvarchar(80)       NULL,
    DateOfBirth          datetimeoffset     NULL,
    IsVerified           bit                NOT NULL DEFAULT 0,
    LicenseExpiryDate    datetimeoffset     NOT NULL DEFAULT SYSDATETIMEOFFSET(),
    LicenseNumber        nvarchar(50)       NOT NULL UNIQUE,
    PhoneNumber          nvarchar(30)       NOT NULL,
    ProfileImageUrl      nvarchar(max)      NULL,
    UserId               uniqueidentifier   NOT NULL UNIQUE
);
GO

CREATE TABLE rntldf.Vehicles (
    Id                   uniqueidentifier   NOT NULL DEFAULT NEWID() PRIMARY KEY,
    BranchId             uniqueidentifier   NULL,
    Brand                nvarchar(60)       NOT NULL,
    CategoryId           uniqueidentifier   NOT NULL,
    Color                nvarchar(40)       NULL,
    ColorId              uniqueidentifier   NOT NULL,
    CreatedAt            datetimeoffset     NOT NULL DEFAULT SYSDATETIMEOFFSET(),
    DailyPrice           decimal(18,2)      NOT NULL DEFAULT 0,
    FuelType             nvarchar(30)       NOT NULL,
    ImageUrl             nvarchar(500)      NULL,
    IsActive             bit                NOT NULL DEFAULT 1,
    IsFeatured           bit                NOT NULL DEFAULT 0,
    Mileage              int                NOT NULL DEFAULT 0,
    Model                nvarchar(60)       NOT NULL,
    ModelYear            int                NOT NULL DEFAULT 0,
    PlateNumber          nvarchar(20)       NOT NULL UNIQUE,
    SeatCount            int                NOT NULL DEFAULT 0,
    Status               nvarchar(30)       NOT NULL DEFAULT N'Available',
    Transmission         nvarchar(30)       NOT NULL,
    VehicleModelId       uniqueidentifier   NOT NULL,
    FOREIGN KEY (BranchId) REFERENCES rntldf.Branches (Id),
    FOREIGN KEY (CategoryId) REFERENCES rntldf.VehicleCategories (Id)
);
GO

CREATE TABLE rntldf.Reservations (
    Id                   uniqueidentifier   NOT NULL DEFAULT NEWID() PRIMARY KEY,
    CancelledAt          datetimeoffset     NULL,
    CompletedAt          datetimeoffset     NULL,
    ConfirmedAt          datetimeoffset     NULL,
    CreatedAt            datetimeoffset     NOT NULL DEFAULT SYSDATETIMEOFFSET(),
    CustomerProfileId    uniqueidentifier   NOT NULL,
    DailyRate            decimal(18,2)      NOT NULL DEFAULT 0,
    DepositAmount        decimal(18,2)      NOT NULL DEFAULT 0,
    EndDate              datetimeoffset     NOT NULL DEFAULT SYSDATETIMEOFFSET(),
    HandledBy            nvarchar(256)      NULL,
    Notes                nvarchar(500)      NULL,
    PickedUpAt           datetimeoffset     NULL,
    PickupBranchId       uniqueidentifier   NOT NULL,
    ReservationNumber    nvarchar(30)       NOT NULL UNIQUE,
    ReturnBranchId       uniqueidentifier   NOT NULL,
    ReturnedAt           datetimeoffset     NULL,
    StaffNote            nvarchar(500)      NULL,
    StartDate            datetimeoffset     NOT NULL DEFAULT SYSDATETIMEOFFSET(),
    Status               nvarchar(30)       NOT NULL DEFAULT N'Pending',
    TotalPrice           decimal(18,2)      NOT NULL DEFAULT 0,
    VehicleId            uniqueidentifier   NOT NULL,
    FOREIGN KEY (PickupBranchId) REFERENCES rntldf.Branches (Id),
    FOREIGN KEY (ReturnBranchId) REFERENCES rntldf.Branches (Id),
    FOREIGN KEY (CustomerProfileId) REFERENCES rntldf.CustomerProfiles (Id),
    FOREIGN KEY (VehicleId) REFERENCES rntldf.Vehicles (Id)
);
GO

CREATE TABLE rntldf.Payments (
    Id                   uniqueidentifier   NOT NULL DEFAULT NEWID() PRIMARY KEY,
    Amount               decimal(18,2)      NOT NULL DEFAULT 0,
    CreatedAt            datetimeoffset     NOT NULL DEFAULT SYSDATETIMEOFFSET(),
    PaidAt               datetimeoffset     NULL,
    PaymentMethod        nvarchar(30)       NOT NULL,
    ReservationId        uniqueidentifier   NOT NULL,
    Status               nvarchar(30)       NOT NULL DEFAULT N'Pending',
    TransactionReference nvarchar(100)      NULL,
    FOREIGN KEY (ReservationId) REFERENCES rntldf.Reservations (Id)
);
GO

CREATE TABLE rntldf.Locationsdata (
    Id                   uniqueidentifier   NOT NULL PRIMARY KEY,
    Address              nvarchar(300)      NULL,
    IsActive             bit                NULL,
    Name                 nvarchar(150)      NOT NULL
);
GO
