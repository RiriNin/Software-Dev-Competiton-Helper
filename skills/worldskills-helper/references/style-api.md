# Style: ASP.NET Core Web API + EF Core (scaffolded)

Derived from the user's BruneiApi, CrewApi, S3_LyonApi, IndonesiaApi.

## Create

VS: New Project -> ASP.NET Core Web API (controllers, OpenAPI on, HTTPS optional). CLI equivalent:

```powershell
dotnet new webapi --use-controllers -n <Name>Api -o <dir>\<Name>Api\<Name>Api
```

Packages (match the user's cached versions; check with `Check-OfflineCache.ps1`):
`Microsoft.EntityFrameworkCore.SqlServer`, `Microsoft.EntityFrameworkCore.Design`,
`Microsoft.EntityFrameworkCore.Tools`, `Swashbuckle.AspNetCore`, (optional) `Microsoft.VisualStudio.Web.CodeGeneration.Design`.

## DB-first scaffold

appsettings.json:
```json
"ConnectionStrings": { "<Db>": "Server=.\\SQLEXPRESS;Database=<Db>;User Id=sa;Password=ad;TrustServerCertificate=True" }
```
Scaffold (Package Manager Console `Scaffold-DbContext "Name=<Db>" Microsoft.EntityFrameworkCore.SqlServer -OutputDir Models`, or CLI):
```powershell
dotnet ef dbcontext scaffold "Name=ConnectionStrings:<Db>" Microsoft.EntityFrameworkCore.SqlServer -o Models
```
Result: `Models/<Db>Context.cs` with `OnConfiguring => optionsBuilder.UseSqlServer("Name=<Db>")`.

## Program.cs (user's shape)

```csharp
using <Name>Api.Models;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddDbContext<<Db>Context>();
builder.Services.AddControllers();
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddOpenApi();
builder.Services.AddSwaggerGen();

var app = builder.Build();
if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
    app.UseSwagger();
    app.UseSwaggerUI();
}
app.UseAuthorization();
app.MapControllers();
app.Run();
```

- Loop with navigation properties -> add
  `.AddJsonOptions(o => o.JsonSerializerOptions.ReferenceHandler = System.Text.Json.Serialization.ReferenceHandler.IgnoreCycles)`
  or (preferred, user style) return anonymous objects with only the needed fields.
- For an Android client remove `app.UseHttpsRedirection()` and use the `http` profile port from
  `Properties/launchSettings.json`. Listen on all interfaces when testing on a real phone:
  `"applicationUrl": "http://0.0.0.0:5101"`.

## Controllers

- Simple CRUD: VS scaffold "API Controller with actions, using Entity Framework" (constructor-injected `_context`) -
  fine as generated.
- Custom endpoints (user style, CrewApi): `[Route("api")]` controller with explicit routes
  `[HttpGet("food")]`, query parameters as method args, `return Ok(new { ... })`,
  `Unauthorized(new { message = "..." })`, static `Nin.db` context and static helpers in `Nin.cs`.
- Return exactly the JSON shape the TP / mobile app needs (camelCase by default).
- CSV text from upstream: `TextFieldParser` over a `StringReader` (`Microsoft.VisualBasic.FileIO`).
- Expression strings: `new DataTable().Compute(expr, "")`.

## Test (cheap)

```powershell
dotnet run --project <csproj> --launch-profile http   # run in background
Invoke-RestMethod http://localhost:<port>/api/<route> | ConvertTo-Json -Depth 5
```
