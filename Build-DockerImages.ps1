param(
    [Parameter(Mandatory=$true)]
    [string]$ConfigFile,

    [Parameter(Mandatory=$true)]
    [string]$Configuration = "Release",

    [Parameter(Mandatory=$false)]
    [switch]$RunCompose,

    [Parameter(Mandatory=$false)]
    [switch]$DetachCompose = $true,

    [Parameter(Mandatory=$false)]
    [switch]$SkipDotnetPublish
)

$ErrorActionPreference = "Stop"

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $color = switch ($Level) {
        "ERROR" { "Red" }
        "WARN" { "Yellow" }
        "SUCCESS" { "Green" }
        "INFO" { "Cyan" }
        default { "White" }
    }
    Write-Host "[$timestamp] [$Level] $Message" -ForegroundColor $color
}

function Write-Section {
    param([string]$Title)
    Write-Host "`n========================================" -ForegroundColor Magenta
    Write-Host "  $Title" -ForegroundColor Magenta
    Write-Host "========================================`n" -ForegroundColor Magenta
}

function Build-DotNetProject {
    param(
        [string]$ProjectPath,
        [string]$ProjectName,
        [string]$Config,
        [string]$OutputPath
    )

    Push-Location $ProjectPath
    try {
        $projectFiles = Get-ChildItem -Path . -Filter "*.csproj" -Recurse
        if ($projectFiles.Count -eq 0) {
            throw "No .csproj files found in $ProjectPath"
        }

        Write-Log "Found $($projectFiles.Count) .NET project(s) in $ProjectName"

        Write-Log "Restoring NuGet packages for $ProjectName..."
        dotnet restore

        if ($LASTEXITCODE -ne 0) {
            throw "Failed to restore NuGet packages for $ProjectName"
        }

        # Publish .NET application
        Write-Log "Publishing $ProjectName in $Config configuration"
        dotnet publish -c $Config -o "$OutputPath/publish/$ProjectName" --no-restore

        if ($LASTEXITCODE -ne 0) {
            throw "Failed to publish $ProjectName"
        }

        Write-Log "$ProjectName published successfully" "SUCCESS"
        return $true
    } finally {
        Pop-Location
    }
}

function Build-DockerImage {
    param(
        [string]$PublishProjectPath,
        [string]$ImageName,
        [string]$ImageTag,
        [string]$DockerfilePath
    )

    Push-Location $ProjectPath
    try {
        if(-not (Test-Path $DockerfilePath)) {
            throw "Dockerfile not found at: $DockerfilePath"
        }

        $fullImageName = "$ImageName`:$ImageTag"
        Write-Log "Building Docker image: $fullImageName"

        docker build `
            -f $DockerfilePath `
            -t $fullImageName `
            $PublishProjectPath

        if ($LASTEXITCODE -ne 0) {
            throw "Docker build failed for $ImageName"
        }

        Write-Log "Docker image built successfully: $fullImageName" "SUCCESS"
    } finally {
        Pop-Location
    }
}

try {
    if (-not (Test-Path $ConfigFile)) {
        Write-Log "Configuration file '$ConfigFile' not found" "ERROR"
        exit 1
    }

    $currentPath = (Get-Location).path

    Write-Section "Loading Build Configuration"

    # Load configuration
    $config = Get-Content -Path $ConfigFile | ConvertFrom-Json

    if (-not $config.projects -or $config.projects.Count -eq 0) {
        Write-Log "No projects defined in the configuration file" "ERROR"
        exit 1
    }

    $projects = $config.projects

    Write-Log "Found $($projects.Count) project(s) to build"

    # Build each project
    $builtProjects = @()

    foreach ($project in $projects) {
        Write-Section "Building: $($project.name)"

        $basePath = if ($config.repositoryPath) { $config.repositoryPath } else { "." }
        $projectPath = Join-Path $basePath $project.path
        $imageName = $project.imageName
        $imageTag = if ($project.imageTag) { $project.imageTag } else { "latest" }
        $dockefilePath = Join-Path $currentPath "$($project.name).Dockerfile"
        $publishProjectPath = Join-Path $currentPath "publish/$($project.name)"

        # Validate project path
        if (-not (Test-Path $projectPath)) {
            Write-Log "Project path '$projectPath' not found" "ERROR"
            continue
        }

        Write-Log "Project: $($project.name)"
        Write-Log "Path: $projectPath"
        Write-Log "Image: $imageName`:$imageTag"

        # Build .NET project
        if (-not $SkipDotnetPublish){
            $buildSuccess = Build-DotNetProject -ProjectPath $projectPath -ProjectName $project.name -Config $Configuration -OutputPath currentPath
            if (-not $buildSuccess) {
                Write-Log "Skipping Docker image build for $($project.name) due to build failure" "WARN"
                continue
            }
        }

        Build-DockerImage `
            -PublishProjectPath $publishProjectPath `
            -ImageName $imageName `
            -ImageTag $imageTag `
            -DockerfilePath $dockefilePath

        $builtProjects += $project.name
    }

    Write-Section "Build Summary"
    Write-Log "Successfully built projects: $($builtProjects -join ', ')" "SUCCESS"
    foreach ($project in $builtProjects) {
        Write-Log "  ✓ $project" "SUCCESS"
    }

    # Run docker-compose if requested
    if ($RunCompose) {
        Write-Section "Starting Docker Compose"

        $composeFile = if ($config.composeFile) { $config.composeFile } else { "docker-compose.yml" }

        if (-not (Test-Path $composeFile)) {
            Write-Log "Docker Compose file '$composeFile' not found." "ERROR"
            exit 1
        }

        Write-Log "Compose file: $composeFile"

        # Stop existing containers
        Write-Log "Stopping existing containers..."
        docker compose -p $config.projectName -f $composeFile down

        # Start services
        if ($DetachCompose) {
            Write-Log "Starting services in detached mode..."
            docker compose -p $config.projectName -f $composeFile up -d
        } else {
            Write-Log "Starting services in foreground mode..."
            docker compose -p $config.projectName -f $composeFile up
        }

        if ($LASTEXITCODE -ne 0) {
            Write-Log "Failed to start Docker Compose services" "ERROR"
            exit 1
        }

        if ($DetachCompose) {
            Write-Log "Docker Compose services started in detached mode" "SUCCESS"

            # Show running containers
            Write-Host "`n"
            docker compose -p $config.projectName -f $composeFile ps
            Write-Host "`n"
            Write-Log " To view logs: docker compose -f $composeFile logs -f" "INFO"
            Write-Log " To stop services: docker compose -f $composeFile down" "INFO"
        }
    }
} catch {
    Write-Log "Error: $_" "ERROR"
    Write-Log $_.ScriptStackTrace "ERROR"
    exit 1
}

Write-Section "Completed Successfully"