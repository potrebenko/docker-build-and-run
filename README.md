# Build and Run Docker

This project provides scripts to build and run Docker images from configuration files. The projects are built locally to ensure access to private NuGet repositories and other resources unavailable during Docker builds.

## Prerequisites

- PowerShell 5.0 or later
- Docker installed and running
- A valid `build-config.json` configuration file
- A `Dockerfile` for all services described in the configuration file
- A configured `docker compose file` to run all services atomatically

## Available parameters

- `ConfigFile` (required): Path to the JSON configuration file
- `Configuration` (required): Build configuration, defaults to "Release"
- `RunCompose` (optional): Switch to run docker-compose after building
- `DetachCompose` (optional): Run docker-compose in detached mode, defaults to true
- `SkipDotnetPublish` (optional): Skip .NET project publishing step

## Usage
### Basic build only
```powershell
./Build-DockerImages.ps1 -ConfigFile build-config.json
```

### Build and run docker-compose
```powershell
./Build-DockerImages.ps1 -ConfigFile build-config.json -RunCompose
```

### Build with custom configuration
```powershell
./Build-DockerImages.ps1 -ConfigFile build-config.json -Configuration Debug
```

### Build and run docker-compose in foreground
```powershell
./Build-DockerImages.ps1 -ConfigFile build-config.json -RunCompose -DetachCompose:$false
```

### Skip .NET publishing
```powershell
./Build-DockerImages.ps1 -ConfigFile build-config.json -SkipDotnetPublish
```