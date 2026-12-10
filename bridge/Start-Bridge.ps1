$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$picker = New-Object System.Windows.Forms.FolderBrowserDialog
$picker.Description = 'Selecciona la carpeta de vídeos que quieres compartir con tu iPhone'
if ($picker.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { exit }
$videoFolder = $picker.SelectedPath
$localAddresses = @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object {
    $_.IPAddress -match '^(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[01])\.)' -and $_.AddressState -eq 'Preferred'
})
if ($localAddresses.Count -eq 0) { throw 'No se encontró una IPv4 privada. Conecta el PC a tu red local.' }
for ($i = 0; $i -lt $localAddresses.Count; $i++) {
    Write-Host "[$i] $($localAddresses[$i].InterfaceAlias): $($localAddresses[$i].IPAddress)"
}
$choice = 0
if ($localAddresses.Count -gt 1) {
    $value = Read-Host 'Número de la conexión que comparte red con el iPhone'
    if (-not [int]::TryParse($value, [ref]$choice) -or $choice -lt 0 -or $choice -ge $localAddresses.Count) { throw 'Selección no válida' }
}
& py -3 (Join-Path $PSScriptRoot 'bridge.py') --folder $videoFolder --host $localAddresses[$choice].IPAddress
if ($LASTEXITCODE -ne 0) { Read-Host 'No se pudo iniciar. Comprueba que tienes Python 3.11 o posterior. Pulsa Intro para cerrar' }
