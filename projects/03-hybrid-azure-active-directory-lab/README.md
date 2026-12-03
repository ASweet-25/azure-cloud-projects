# Project 03 — Hybrid Azure Active Directory Lab

**Status:** In progress | **Started:** November 2026 | **Updated:** December 3, 2026  
**Focus:** Azure infrastructure, Windows Server administration, Active Directory, networking, and secure remote access

## Project overview

I'm a Windows systems administrator building my Azure administration skills by creating and troubleshooting a small Windows domain environment hosted in Microsoft Azure.

The lab now uses **two Azure virtual machines**: DC01 (Windows Server 2025 domain controller) and PC02 (Windows 11 Pro client). I connect remotely from my Mac using **Windows App** for Remote Desktop. PC01, the previous Windows 11 UTM VM on my Mac, is **no longer part of the active lab**.

I'm documenting the changes as I work so this project reflects a real learning process, including networking, DNS, domain joining, access troubleshooting, and keeping Azure costs manageable.

## Business problem I'm practicing

A small business needs a central directory for its Windows users and computers, with secure administrator access to cloud-hosted machines. This lab models those basic needs without pretending to be a production deployment.

### Current environment

| Component | Current role |
|---|---|
| **DC01** | Azure Windows Server 2025 VM; Active Directory Domain Services and DNS for `corp.lab.test`; private IP `10.10.1.10` |
| **PC02** | Azure Windows 11 Pro VM; joined to the domain; client for AD, DNS, and Group Policy exercises |
| **Mac / Windows App** | Local administrator workstation; Windows App is the Remote Desktop client used to connect to DC01 and PC02 |
| **PC01 (retired from lab)** | Former Windows 11 UTM VM on the Mac; **not used** in the current environment |
| **Azure VNet** | `10.10.0.0/16`, with separated server and user subnets |
| **Tailscale** | Previously set up for private connectivity; VPN/tunnel configuration is a separate consideration from the Windows App client |

### Network layout

- **VNet:** `10.10.0.0/16`
- **Servers subnet:** `10.10.1.0/24` (DC01: `10.10.1.10`)
- **Users subnet:** `10.10.3.0/24` (PC02)
- **AzureBastionSubnet:** `10.10.2.0/26` was used during Bastion experiments; its removal is part of the cost-saving plan.
- **DNS for the Azure Windows clients:** DC01 at `10.10.1.10`
- **NSGs:** Network security groups have been created; attachment and effective-rule verification remain part of the lab work.

### Current architecture (simplified)

```text
                  Administrator's Mac
                  Windows App (RDP client)
                           |
             Remote-access network path*
                           |
                 Microsoft Azure
                VNet 10.10.0.0/16
                  /             \
                 /               \
   Servers subnet                 Users subnet
   10.10.1.0/24                  10.10.3.0/24
         |                              |
   DC01 — 10.10.1.10                 PC02
   Windows Server 2025               Windows 11 Pro
   AD DS + DNS                       Domain-joined
         |______________________________|
           AD / DNS / domain services

*Windows App is the client for remote desktop connections,
 not the network tunnel or a hosted remote-access service.
 The underlying RDP network path depends on the current
 VPN/private-access or public-IP configuration.
```

> The previous README diagram and description showed PC01 as the active client. This text diagram supersedes that earlier topology until an updated architecture image is added.

## Work completed

1. Deployed **DC01** as a Windows Server 2025 Azure VM with private IP `10.10.1.10`.
2. Configured the Azure virtual network and dedicated server and user subnets.
3. Installed Active Directory Domain Services and DNS; promoted DC01 for `corp.lab.test`.
4. Set Azure VNet DNS to DC01's private IP and tested AD DNS records.
5. Deployed **PC02** as a Windows 11 Pro VM in Azure and joined it to the domain.
6. Used **Windows App on macOS** for Remote Desktop connections to DC01 and PC02.
7. Experimented with Azure Bastion, public IP connectivity, and Tailscale while learning the tradeoffs between accessibility, network security, and cost.
8. Practiced **Azure Network Watcher** connectivity diagnostics between PC02 and DC01, including NSG diagnostics and next-hop tests.
9. Reviewed VM cost controls, shutdown/deallocation, and removing unnecessary Azure resources.
10. Retired **PC01 (UTM)** from the active project architecture.

## Problems I worked through

| Problem | Approach / lesson |
|---|---|
| Remote desktop access to Azure VMs | Compared Bastion, public IP, and Tailscale options; used Windows App as the Mac RDP client. The client and secure network path are different components. |
| Domain join and DNS | Pointed Windows client DNS to DC01 and validated domain-controller records and connectivity. |
| Network connectivity across subnets | Used Azure Network Watcher for connectivity, NSG, next-hop, and port checks; investigated timeouts rather than assuming an allowed NSG rule guarantees application connectivity. |
| Azure VM operating costs | Reviewed auto-shutdown, deallocation, Bastion cost, and unnecessary resources before leaving the lab running. |
| Previous UTM VM networking | Worked through guest network-driver problems during the earlier PC01 phase; PC01 is no longer in use. |

## What I'm working on next

- [ ] Confirm current RDP access path and effective NSG assignments for DC01 and PC02.
- [ ] Continue testing DNS, Kerberos, and AD connectivity between PC02 and DC01.
- [ ] Create and manage organizational units, users, and groups.
- [ ] Apply and verify Group Policy using PC02.
- [ ] Practice domain-controller troubleshooting, recovery, and eventually multi-DC replication.
- [ ] Verify shutdown/deallocation and remove unneeded Azure resources to control cost.
- [ ] Add screenshots and an updated architecture graphic reflecting DC01 + PC02 (not PC01).

## Skills demonstrated so far

**Azure:** Virtual Machines, virtual networks, subnets, Network Watcher, NSG diagnostics, Azure Portal, PowerShell, Bastion evaluation, and cost optimization.

**Windows administration:** Windows Server 2025, AD DS, DNS, domain join, Windows 11 Pro, Remote Desktop via Windows App, PowerShell, and structured troubleshooting.

---

*This is a hands-on learning project. Configuration details and future tasks are updated as they are verified.*
