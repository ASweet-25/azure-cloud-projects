<#
.SYNOPSIS
    Deploy a fresh Windows server using DC01 as the Azure configuration reference.
.DESCRIPTION
    Matches DC01's region, VM size, Marketplace image, generation, security,
    OS disk size/type and subnet. Creates separate DC02 resources. Never clones
    DC01's disk or changes its settings. Installs Tailscale, but does not sign in
    or promote DC02. Run from PowerShell 7 on Mac with Az modules.
.EXAMPLE
    ./New-DC02-v2.ps1 -WhatIf
.EXAMPLE
    ./New-DC02-v2.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$PrivateIP = '10.10.1.11')
$ErrorActionPreference = 'Stop'
$rg = 'RG-WINDOWS-LAB'
$name = 'dc02'

# STAGE 1 - Discover DC01. These are read-only Azure API calls.
$ctx = Get-AzContext
if (-not $ctx) { throw 'Run Connect-AzAccount first.' }
$dc = Get-AzVM -ResourceGroupName $rg -Name dc01
$location = $dc.Location
$size = $dc.HardwareProfile.VmSize
$ref = $dc.StorageProfile.ImageReference
if (-not ($ref.Publisher -and $ref.Offer -and $ref.Sku)) {
    throw 'DC01 does not have a supported Marketplace image reference.'
}
if ($dc.Plan) { throw 'Marketplace purchase plan requires manual review.' }
# ExactVersion is the image actually deployed, even if Version says latest.
$version = if ($ref.ExactVersion) { $ref.ExactVersion } else { $ref.Version }
if (-not $version -or $version -eq 'latest') {
    throw 'Cannot identify DC01 exact image version. Review its image reference.'
}
$image = Get-AzVMImage -Location $location -PublisherName $ref.Publisher -Offer $ref.Offer -Skus $ref.Sku -Version $version
$diskId = $dc.StorageProfile.OsDisk.ManagedDisk.Id
if (-not $diskId) { throw 'DC01 must have a managed OS disk.' }
$disk = Get-AzDisk -ResourceGroupName ($diskId -split '/')[4] -DiskName ($diskId -split '/')[-1]
# Generation belongs to the image/disk, not an arbitrary VM configuration flag.
if (-not $image.HyperVGeneration -or $image.HyperVGeneration -ne $disk.HyperVGeneration) {
    throw 'Source image generation does not match DC01 OS disk, or could not be verified.'
}
$security = if ($dc.SecurityProfile.SecurityType) { $dc.SecurityProfile.SecurityType } else { 'Standard' }
if ($security -notin @('Standard','TrustedLaunch')) { throw "Unsupported security type: $security" }
if ($security -eq 'TrustedLaunch' -and (-not $dc.SecurityProfile.UefiSettings -or $image.HyperVGeneration -ne 'V2')) { throw 'Cannot verify Trusted Launch UEFI settings.' }

# STAGE 2 - Discover networking. DC02 uses its own NIC and IP, not DC01's.
if (@($dc.NetworkProfile.NetworkInterfaces).Count -ne 1) { throw 'Review DC01 multiple NICs manually.' }
$nicId = $dc.NetworkProfile.NetworkInterfaces[0].Id
$sourceNic = Get-AzNetworkInterface -ResourceGroupName ($nicId -split '/')[4] -Name ($nicId -split '/')[-1]
if (@($sourceNic.IpConfigurations).Count -ne 1) { throw 'Review DC01 multiple IP configurations manually.' }
$subnetId = $sourceNic.IpConfigurations[0].Subnet.Id
$dns = $sourceNic.IpConfigurations[0].PrivateIpAddress
if ($dns -ne '10.10.1.10') { throw "Unexpected DC01 IP: $dns" }
$vnet = Get-AzVirtualNetwork -ResourceGroupName ($subnetId -split '/')[4] -Name ($subnetId -split '/')[8]
# STAGE 3 - Preflight. The last failure may have created billable resources.
# Never automatically delete or overwrite them. Inspect before retrying.
$existing = @(Get-AzResource -ResourceGroupName $rg | Where-Object Name -in @('dc02','NIC-DC02','NSG-DC02','PIP-DC02','OS-DC02'))
[pscustomobject]@{
    Subscription = $ctx.Subscription.Name; Region = $location; Size = $size
    Image = "$($ref.Publisher):$($ref.Offer):$($ref.Sku):$version"
    Generation = $image.HyperVGeneration; Security = $security
    SecureBoot = $dc.SecurityProfile.UefiSettings.SecureBootEnabled
    vTPM = $dc.SecurityProfile.UefiSettings.VTpmEnabled
    DiskGB = $disk.DiskSizeGB; DiskSKU = $disk.Sku.Name
    PrivateIP = $PrivateIP; DNS = $dns; Subnet = ($subnetId -split '/')[-1]
} | Format-List | Out-Host
if ($existing.Count) {
    $existing | Select-Object Name, ResourceType | Format-Table | Out-Host
    throw 'DC02 resources already exist. Inspect failed deployment before retrying.'
}
if (-not (Test-AzPrivateIPAddressAvailability -VirtualNetwork $vnet -IPAddress $PrivateIP).Available) { throw "$PrivateIP unavailable." }
# Match managed boot diagnostics; do not silently reuse custom storage.
$diag = $dc.DiagnosticsProfile.BootDiagnostics
if ($diag.Enabled -and $diag.StorageUri) { throw 'DC01 uses custom boot diagnostics storage; review manually.' }
# WhatIf stops here before credentials or resource creation.
if (-not $PSCmdlet.ShouldProcess("$rg/$name", 'Create DC02 and dedicated billable resources')) { return }
$cred = Get-Credential -Message 'Choose a new local administrator for DC02'
if (-not $cred) { throw 'Credentials required.' }

# STAGE 4 - Assemble fresh VM definition. No copying of AD database or OS disk.
$vm = New-AzVMConfig -VMName $name -VMSize $size -SecurityType $security
if ($security -eq 'TrustedLaunch') {
    $vm = Set-AzVMUefi -VM $vm -EnableSecureBoot ([bool]$dc.SecurityProfile.UefiSettings.SecureBootEnabled) -EnableVtpm ([bool]$dc.SecurityProfile.UefiSettings.VTpmEnabled)
}
$vm = Set-AzVMOperatingSystem -VM $vm -Windows -ComputerName $name -Credential $cred -ProvisionVMAgent -EnableAutoUpdate
$vm = Set-AzVMSourceImage -VM $vm -PublisherName $ref.Publisher -Offer $ref.Offer -Skus $ref.Sku -Version $version
$vm = Set-AzVMOSDisk -VM $vm -Name OS-DC02 -CreateOption FromImage -StorageAccountType $disk.Sku.Name -DiskSizeInGB $disk.DiskSizeGB
if ($diag.Enabled) { $vm = Set-AzVMBootDiagnostic -VM $vm -Enable } else { $vm = Set-AzVMBootDiagnostic -VM $vm -Disable }

# STAGE 5 - Dedicated networking. Block public inbound; allow outbound for Tailscale.
$deny = New-AzNetworkSecurityRuleConfig -Name DenyInternetInbound -Priority 100 -Direction Inbound -Access Deny -Protocol '*' -SourceAddressPrefix Internet -SourcePortRange '*' -DestinationAddressPrefix '*' -DestinationPortRange '*'
$nsg = New-AzNetworkSecurityGroup -ResourceGroupName $rg -Location $location -Name NSG-DC02 -SecurityRules $deny
$pip = New-AzPublicIpAddress -ResourceGroupName $rg -Location $location -Name PIP-DC02 -Sku Standard -AllocationMethod Static -IpAddressVersion IPv4
# Set static IP on Azure NIC; leave guest Ethernet on DHCP. DNS points at DC01.
$ipconfig = New-AzNetworkInterfaceIpConfig -Name ipconfig1 -SubnetId $subnetId -PrivateIpAddress $PrivateIP -PublicIpAddressId $pip.Id
$nic = New-AzNetworkInterface -ResourceGroupName $rg -Location $location -Name NIC-DC02 -IpConfiguration $ipconfig -NetworkSecurityGroupId $nsg.Id -DnsServer @($dns)
$vm = Add-AzVMNetworkInterface -VM $vm -Id $nic.Id
# Quota and capacity can still prevent creation; inspect partial resources if so.
New-AzVM -ResourceGroupName $rg -Location $location -VM $vm | Out-Null

# STAGE 6 - Guest setup. Azure Run Command executes inside Windows, not on Mac.
$guest = @'
$ErrorActionPreference = 'Stop'
if (-not (Test-NetConnection 10.10.1.10 -Port 53 -InformationLevel Quiet)) { throw 'DC01 TCP DNS unreachable.' }
$msi = Join-Path $env:TEMP 'tailscale-setup.msi'
Invoke-WebRequest -Uri 'https://pkgs.tailscale.com/stable/tailscale-setup-latest-amd64.msi' -OutFile $msi
if ((Get-AuthenticodeSignature $msi).Status -ne 'Valid') { throw 'Installer signature invalid.' }
$p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru
if ($p.ExitCode -notin @(0,3010)) { throw "Tailscale installer exit code: $($p.ExitCode)" }
Get-Service Tailscale
if ($p.ExitCode -eq 3010) { Write-Warning 'Reboot required.' }
Write-Output 'TAILSCALE_INSTALLED'
'@
$result = Invoke-AzVMRunCommand -ResourceGroupName $rg -VMName $name -CommandId RunPowerShellScript -ScriptString $guest
$result.Value | ForEach-Object { Write-Host $_.Message }
if (($result.Value.Message -join ' ') -notmatch 'TAILSCALE_INSTALLED') { throw 'VM exists; guest installation not verified. Do not rerun deployment.' }
# STAGE 7 - Manual training: Tailscale sign-in, RDP, domain join, AD DS promotion.
Write-Host 'Next: authenticate Tailscale and verify private RDP, DNS and domain discovery.'
Write-Warning 'Public IP retained for outbound access. Remove only when deallocated or alternative egress works. Configure auto-shutdown separately.'
