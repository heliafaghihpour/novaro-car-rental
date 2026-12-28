# NOVARO Car Rental

A luxury car rental web application built on the [Kuika](https://www.kuika.com) low-code platform. Customers browse the fleet and book cars, staff handle pick-ups and returns, and managers run the fleet from a dashboard.

It was a university project by a team of two at Bahçeşehir University (2026–2027 fall semester). All bookings and customers are demo data, and card payments are simulated.

![Fleet page](screenshots/fleet.jpg)

## What is in this repository

Kuika builds the screens in its own editor and does not export them as source code that can be edited. This repository holds the parts that can be read outside Kuika:

- **`queries/`**: the 89 SQL queries behind the screens, sorted by user role
- **`database/tables.sql`**: the design of 7 tables
- **`screenshots/`**: the finished application

The screens themselves are not included, so the application cannot be run from this repository.

## Features

**Customers**
- Search the fleet by brand, type, branch, price range and colour
- See photos, specifications and free cars for each colour
- Book a car, pay a 40% deposit, and pay the rest after the return
- Cancel a booking while it is still pending
- Get notifications, ask questions and leave reviews

**Staff**
- Confirm or reject bookings and hand over cars
- Record returns, including late fees, penalties and damage
- Check availability by car and by branch

**Managers**
- Follow revenue, bookings, cancellations and fleet use, filtered by period and branch
- Manage cars, prices, branches and user roles
- Answer support questions and moderate reviews

## How a booking works

```mermaid
stateDiagram-v2
    [*] --> Pending: customer books
    Pending --> Confirmed: deposit paid, staff confirms
    Pending --> Cancelled: cancelled, rejected or unpaid
    Confirmed --> Active: car picked up
    Confirmed --> Cancelled: staff cancels
    Active --> Returned: staff records the return
    Returned --> Completed: final bill paid
```

- **No double booking.** The car is checked and reserved in one transaction. It locks the rows it reads, so two customers cannot take the same car for overlapping dates.
- **Unpaid bookings expire.** A booking without a paid deposit holds the car for 30 minutes.
- **Late returns.** The first hour is free. After that, the suggested fee is one daily rate for each day started, and staff can change it.
- **Final bill.** The remaining 60% plus any late, penalty and damage fees.
- **Card details** are checked for format only and are not saved by these queries.
- **Roles.** Kuika checks on the server that the user is a manager before it changes a role, price or branch. Many queries check the role again.

## Where to start reading

| Query | File |
| --- | --- |
| Creating a reservation | [`queries/customer/booking.sql`](queries/customer/booking.sql) |
| Checking availability | [`queries/customer/car_details.sql`](queries/customer/car_details.sql) |
| Recording a return | [`queries/staff/returns.sql`](queries/staff/returns.sql) |
| Dashboard figures | [`queries/manager/dashboard.sql`](queries/manager/dashboard.sql) |

## Database

The application runs on Microsoft SQL Server. These are the main tables with a known design:

```mermaid
erDiagram
    Branches |o--o{ Vehicles : keeps
    VehicleCategories ||--o{ Vehicles : groups
    CustomerProfiles ||--o{ Reservations : makes
    Vehicles ||--o{ Reservations : "is booked in"
    Branches ||--o{ Reservations : "pick-up and return"
    Reservations ||--o{ Payments : has
```

The Kuika export did not include the design of 9 other tables that the queries use: `VehicleModels`, `VehicleModelColors`, `StaffMembers`, `ReturnReports`, `ReservationArchive`, `CustomerNotifications`, `Reviews`, `SupportQuestions` and `SupportSettings`. `dbo.KUser` is Kuika's own user table.

## Screenshots

**Home page**

![Home page](screenshots/home.jpg)

**Car details**

![Car details](screenshots/car_details.jpg)

**Manager dashboard (demo data)**

![Manager dashboard](screenshots/dashboard.jpg)

![Dashboard charts](screenshots/dashboard_charts.jpg)

## Built with

Kuika, Microsoft SQL Server (T-SQL)

## Authors

- Helia Faghihpour
- Sasan Shafieimatanagh
