# Synthetic landing-zone demo

Open `AzureAccessExplorer.html` directly in a modern browser. All four mock exports are embedded; no sign-in, server or Azure/Graph modules are needed.

Every name, ID, membership, resource and access assignment is synthetic. No data is read from `AccessExplorerReport`. Role definitions are illustrative, not authoritative permission inventories. Unknown principals include simulated missing identities, deleted entities and service principals that cannot be resolved from the user/group inventory.

The management-group hierarchy follows the Azure Landing Zone reference pattern:

```text
Tenant Root Group
  Contoso Landing Zone
    Platform
      Management
      Connectivity
      Identity
    Landing Zones
      Corp
      Online
    Sandbox
    Decommissioned
```

Corp and Online each have four subscriptions. The demo also contains platform, sandbox and retired subscriptions, four resource groups per subscription, and network, compute, storage, application, database, monitoring and registry resources, including child resources.

Half of the resources, roughly a third of resource groups, two subscriptions and two management groups have no direct assignments. Inherited access remains available wherever parent scopes have assignments. This distribution is reproducible when regenerating the demo.

Users include **Bobson Dugnutt**, with direct Reader and conditional storage access, and **Nisse Tuta**, with reproducible randomly distributed access. Assignments cover management groups, subscriptions, resource groups, resources and child resources. Groups include two levels of nesting; assignment examples include permanent, eligible, active time-bound, unknown-duration and conditional access.

## Rebuild after every HTML template change

From the repository root, run:

```powershell
.\Demo\Update-DemoReport.ps1
```

Use `-Open` to open the rebuilt report. This reads only the four checked-in demo exports and the current HTML template through the existing report builder. It replaces the fixed `Demo\AzureAccessExplorer.html` filename rather than accumulating dated reports.

To regenerate all synthetic exports and rebuild the report:

```powershell
.\Demo\New-DemoData.ps1
```

The generator uses a fixed random seed and stable mock IDs. Run it with PowerShell 7; it uses the existing compression helper without changing production code.
