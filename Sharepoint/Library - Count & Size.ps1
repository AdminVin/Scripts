<#
============================================================
SharePoint Online - Library Item Count & Storage Inventory
============================================================

PURPOSE:
- Count all files and folders in a SharePoint document library.
- Include all nested subfolders recursively.
- Display file count, folder count, total item count, and size
  for each top-level folder.
- Display overall library totals.
- Useful for evaluating OneDrive synchronization item counts.
- Excludes SharePoint system "Forms" folder contents.
- READ ONLY - No SharePoint content is modified.

============================================================
CLIENT ID - ONE-TIME SETUP
============================================================

Register an Entra ID application for PnP PowerShell.

Command:
Register-PnPEntraIDAppForInteractiveLogin -ApplicationName "PnP Management Shell" -Tenant "TENANT.onmicrosoft.com"

Use the resulting application Client ID in $ClientID.

============================================================
SHAREPOINT URL
============================================================

Every SharePoint URL breaks down into:

[Site] + [Library] + [Folder Path]

###############################################
# CASE 1 - Site URL contains "/sites/<name>/" #
###############################################

Example:
https://TENANT.sharepoint.com/sites/Admin/Technology/Forms/AllItems.aspx

Site:
https://TENANT.sharepoint.com/sites/Admin

Library:
Technology

Set:
$SourceSiteUrl     = "https://TENANT.sharepoint.com/sites/Admin"
$SourceLibraryPath = "Technology"

########################################################
# CASE 2 - Root site collection (no "/sites/" segment) #
########################################################

Example:
https://TENANT.sharepoint.com/Administration/Forms/AllItems.aspx?id=%2FAdministration%2FAccounting%20Unit

Site:
https://TENANT.sharepoint.com

Library:
Administration

Folder:
Accounting Unit

Set:
$SourceSiteUrl     = "https://TENANT.sharepoint.com"
$SourceLibraryPath = "Administration/Accounting Unit"

##############################################
# CASE 3 - Standard Shared Documents library #
##############################################

Example:
https://TENANT.sharepoint.com/sites/Finance/Shared%20Documents/Forms/AllItems.aspx

Set:
$SourceSiteUrl     = "https://TENANT.sharepoint.com/sites/Finance"
$SourceLibraryPath = "Shared Documents"
#>


# ============================================================
# CONNECTION
# ============================================================

$ClientID = "xxxx-xxx-xxxx"

$SourceSiteUrl     = "https://YOURTENANT.sharepoint.com/sites/Technology"
$SourceLibraryPath = "Shared Documents"

Connect-PnPOnline -Url $SourceSiteUrl -ClientId $ClientID -Interactive -ErrorAction Stop


# ============================================================
# FILE / FOLDER ITEM COUNT
# ============================================================

& {
    $ErrorActionPreference = "Stop"

    $Segments = $SourceLibraryPath.Trim('/') -split '/', 2
    $Library = $Segments[0]
    $SubPath = if ($Segments.Count -gt 1) { $Segments[1].Trim('/') } else { "" }

    Write-Host "`nEnumerating SharePoint library..." -ForegroundColor Yellow

    $List = Get-PnPList -Identity $Library -Includes RootFolder -ErrorAction Stop
    $LibraryRoot = $List.RootFolder.ServerRelativeUrl.TrimEnd('/')

    $RootPath = if ($SubPath) {
        "$LibraryRoot/$SubPath"
    }
    else {
        $LibraryRoot
    }

    $Items = Get-PnPListItem -List $List -PageSize 500 `
        -Fields "FileRef","FSObjType","File_x0020_Size" `
        -ErrorAction Stop

    $Folders = @{}

    [long]$TotalBytes = 0
    $TotalFiles = 0
    $TotalFolders = 0
    $RootFiles = 0

    foreach ($Item in $Items) {

        $Path = [string]$Item["FileRef"]

        if (-not $Path.StartsWith("$RootPath/", [StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $RelativePath = $Path.Substring($RootPath.Length + 1)

        if ($RelativePath -match '(^|/)Forms(/|$)') {
            continue
        }

        $Parts = $RelativePath -split '/'
        $TopFolder = $Parts[0]
        $IsFolder = ([int]$Item["FSObjType"] -eq 1)

        if ($IsFolder) {
            $TotalFolders++
        }
        else {
            $TotalFiles++
            $TotalBytes += [long]$Item["File_x0020_Size"]
        }

        # Files directly in the selected root
        if ($Parts.Count -eq 1 -and -not $IsFolder) {
            $RootFiles++
            continue
        }

        if (-not $Folders.ContainsKey($TopFolder)) {
            $Folders[$TopFolder] = [PSCustomObject]@{
                Folder  = $TopFolder
                Files   = 0
                Folders = 0
                Bytes   = [long]0
            }
        }

        if ($IsFolder) {

            # Exclude the top-level folder itself from nested count
            if ($Parts.Count -gt 1) {
                $Folders[$TopFolder].Folders++
            }

        }
        else {

            $Folders[$TopFolder].Files++
            $Folders[$TopFolder].Bytes += [long]$Item["File_x0020_Size"]

        }
    }

    # ============================================================
    # RESULTS
    # ============================================================

    $Results = @(
        foreach ($Folder in $Folders.Values) {
            [PSCustomObject]@{
                Folder     = $Folder.Folder
                Files      = $Folder.Files
                Folders    = $Folder.Folders
                TotalItems = $Folder.Files + $Folder.Folders + 1
                SizeGB     = [math]::Round($Folder.Bytes / 1GB, 2)
            }
        }
    )

    Write-Host "`n============================================================" -ForegroundColor Cyan
    Write-Host "SHAREPOINT - ONEDRIVE SYNC INVENTORY" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan

    Write-Host "Site:    $SourceSiteUrl"
    Write-Host "Path:    $SourceLibraryPath"

    Write-Host "`n--- FOLDER BREAKDOWN ---" -ForegroundColor Cyan

    $Results |
        Sort-Object TotalItems -Descending |
        Format-Table Folder,Files,Folders,TotalItems,SizeGB -AutoSize

    Write-Host "`n============================================================" -ForegroundColor Cyan
    Write-Host "LIBRARY / SELECTED PATH TOTALS" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan

    Write-Host "Total Files:    $($TotalFiles.ToString('N0'))"
    Write-Host "Total Folders:  $($TotalFolders.ToString('N0'))"
    Write-Host "Total Items:    $(($TotalFiles + $TotalFolders).ToString('N0'))"
    Write-Host "Total Size:     $([math]::Round($TotalBytes / 1GB, 2)) GB"

    Write-Host "============================================================" -ForegroundColor Cyan
}