$efCodeLibraryPath = $1

dotnet ef migrations has-pending-model-changes `
    --project $efCodeLibraryPath `
    --startup-project $efCodeLibraryPath `
    --no-build