# Creates the local development role and database for a native Postgres
# install on Windows. This is the fallback when Docker Compose is unavailable.
# The defaults match .env and docker-compose.yml.
#
# psql must be on PATH. If the current Windows user is not a Postgres role,
# the script falls back to "-U postgres" and psql may prompt for its password.
# You can also set PGUSER/PGPASSWORD before running the script.
[CmdletBinding()]
param(
  [string]$DbUser = "",
  [string]$DbPassword = "",
  [string]$DbName = "",
  [string]$AdminUser = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($DbUser)) {
  $DbUser = if ($env:POSTGRES_USER) { $env:POSTGRES_USER } else { "sayin" }
}
if ([string]::IsNullOrWhiteSpace($DbPassword)) {
  $DbPassword = if ($env:POSTGRES_PASSWORD) { $env:POSTGRES_PASSWORD } else { "sayin" }
}
if ([string]::IsNullOrWhiteSpace($DbName)) {
  $DbName = if ($env:POSTGRES_DB) { $env:POSTGRES_DB } else { "sayin" }
}

function Assert-SimpleIdentifier {
  param([string]$Value, [string]$Name)
  if ($Value -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
    throw "$Name must be a simple SQL identifier"
  }
}

function Quote-SqlLiteral {
  param([string]$Value)
  return $Value.Replace("'", "''")
}

Assert-SimpleIdentifier -Value $DbUser -Name "POSTGRES_USER"
Assert-SimpleIdentifier -Value $DbName -Name "POSTGRES_DB"

$psql = Get-Command psql -ErrorAction SilentlyContinue
if (-not $psql) {
  throw @"
psql was not found on PATH.

Install Postgres, then add its bin directory to PATH. For example:
  C:\Program Files\PostgreSQL\17\bin

Or use Docker Compose: make db-up
"@
}
$psqlPath = $psql.Source

$adminUser = if ($AdminUser) {
  $AdminUser
} elseif ($env:PGUSER) {
  $env:PGUSER
} else {
  "postgres"
}

$adminArgs = @("-d", "postgres")
$adminCheck = & $psqlPath @adminArgs -Atc "SELECT 1" 2>&1
if ($LASTEXITCODE -ne 0) {
  $adminArgs = @("-U", $adminUser, "-d", "postgres")
  $adminCheck = & $psqlPath @adminArgs -Atc "SELECT 1" 2>&1
}
if ($LASTEXITCODE -ne 0) {
  $adminDetails = ($adminCheck | Out-String).Trim()
  throw @"
Could not connect to Postgres.

Try one of these:
  Set PGUSER/PGPASSWORD for the admin account, for example:
    `$env:PGUSER = "postgres"
    `$env:PGPASSWORD = "your-postgres-password"
    pnpm db:local

  Or use Docker Compose:
    make db-up

Details:
$adminDetails
"@
}

function Invoke-AdminPsql {
  param([string[]]$Arguments)
  $output = & $psqlPath @adminArgs @Arguments 2>&1
  if ($LASTEXITCODE -ne 0) {
    throw (($output | Out-String).Trim())
  }
  return (($output | Out-String).Trim())
}

$roleExists = Invoke-AdminPsql -Arguments @(
  "-Atc",
  "SELECT 1 FROM pg_roles WHERE rolname = '$(Quote-SqlLiteral $DbUser)'"
)
if ($roleExists -ne "1") {
  $null = Invoke-AdminPsql -Arguments @(
    "-v", "ON_ERROR_STOP=1",
    "-c",
    "CREATE ROLE `"$DbUser`" LOGIN PASSWORD '$(Quote-SqlLiteral $DbPassword)'"
  )
  Write-Host "Created Postgres role $DbUser"
} else {
  $null = Invoke-AdminPsql -Arguments @(
    "-v", "ON_ERROR_STOP=1",
    "-c",
    "ALTER ROLE `"$DbUser`" WITH LOGIN PASSWORD '$(Quote-SqlLiteral $DbPassword)'"
  )
  Write-Host "Updated Postgres role $DbUser"
}

$dbExists = Invoke-AdminPsql -Arguments @(
  "-Atc",
  "SELECT 1 FROM pg_database WHERE datname = '$(Quote-SqlLiteral $DbName)'"
)
if ($dbExists -ne "1") {
  $null = Invoke-AdminPsql -Arguments @(
    "-v", "ON_ERROR_STOP=1",
    "-c",
    "CREATE DATABASE `"$DbName`" OWNER `"$DbUser`""
  )
  Write-Host "Created Postgres database $DbName"
} else {
  Write-Host "Postgres database $DbName already exists"
}

$appHost = if ($env:PGHOST) { $env:PGHOST } else { "127.0.0.1" }
$appPort = if ($env:PGPORT) { $env:PGPORT } else { "5432" }
$previousPassword = $env:PGPASSWORD
$env:PGPASSWORD = $DbPassword
try {
  & $psqlPath -h $appHost -p $appPort -U $DbUser -d $DbName `
    -Atc "SELECT current_user || '@' || current_database()"
  if ($LASTEXITCODE -ne 0) {
    throw "Could not connect as $DbUser to database $DbName."
  }
} finally {
  if ($null -eq $previousPassword) {
    Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
  } else {
    $env:PGPASSWORD = $previousPassword
  }
}
