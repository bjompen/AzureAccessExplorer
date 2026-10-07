# Azure Access Explorer

Azure Access Explorer exports Entra users and groups, Azure resource hierarchy and RBAC assignments, and Azure role definitions. It builds a self-contained HTML report from gzip-compressed JSON files.

## Prerequisites

- PowerShell 7 or later.
- The Az and Microsoft Graph PowerShell modules used by the scripts:

  ```powershell
  Install-Module -Name Az.Accounts, Az.Resources, Microsoft.Graph.Authentication, Microsoft.Graph.Users, Microsoft.Graph.Groups -Scope CurrentUser
  ```

- The signed-in user must have the Azure and Microsoft Graph access described below.

## Access required

### Azure RBAC

Assign the signed-in user or one of their groups the built-in **Reader** role at the tenant's **root management group**. This lets the exports read management groups, subscriptions, resource groups, resources, role assignments, role definitions, and available PIM role schedule instances throughout the inherited hierarchy.

The root management group is not the same scope as `/` in Azure RBAC. Assigning Reader at the root management group does not necessarily grant access to assignments made at `/`.

To assign the role in the Azure portal:

1. Sign in to [portal.azure.com](https://portal.azure.com) in the correct directory.
2. Search for **Management groups** and open the root management group (its ID is normally the tenant ID).
3. Open **Access control (IAM)**, then **Add** > **Add role assignment**.
4. Select **Reader**, then **Next**.
5. Select the user or group that will run the export, then **Review + assign**.

If the user receives Reader through Azure PIM, activate it before running the export:

1. Sign in to [entra.microsoft.com](https://entra.microsoft.com).
2. Go to **Identity Governance** > **Privileged Identity Management** > **My roles**.
3. Select **Azure resources**, find the eligible Reader assignment at the root management group, and select **Activate**.
4. Complete any required activation steps, such as justification or multifactor authentication, and wait for activation to finish.

PIM schedule details are included only when the tenant supports the relevant PIM features/licensing and the signed-in identity can read those schedules.

### Microsoft Graph delegated permissions

`Start-AzureAccessExplorer.ps1` connects to Microsoft Graph interactively and requests these **delegated** permissions:

| Permission | Used for |
|---|---|
| `User.Read.All` | Read users |
| `Group.Read.All` | Read groups |
| `GroupMember.Read.All` | Read group members and owners |

Tenant-wide admin consent is required. No Graph **application permissions**, client secret, certificate, or custom app registration is required for the interactive flow.

The client enterprise application used by the default `Connect-MgGraph` connection is Microsoft Graph PowerShell. It can appear under either **Microsoft Graph Command Line Tools** or **Microsoft Graph PowerShell**. Verify it by its application (client) ID, not by display name:

```text
14d82eec-204b-4c2f-b7e8-296a70dab67e
```

To grant consent:

1. Sign in to [entra.microsoft.com](https://entra.microsoft.com) as a **Cloud Application Administrator** or **Privileged Role Administrator**.
2. Go to **Entra ID** > **Enterprise apps** > **All applications**.
3. Search for the client ID above. Confirm the Microsoft Graph PowerShell application and verify its client ID before granting consent.
4. Open **Security** > **Permissions**.
5. Review the requested Microsoft Graph delegated permissions and select **Grant admin consent**.
6. Confirm the permissions show consent granted for the tenant.

If the application is not listed yet, run the script once to initiate the Microsoft Graph sign-in and provision the enterprise application, then have an administrator grant consent. The user can rerun the script after consent is granted.

If Microsoft Graph Command Line Tools shows **Need admin approval** and says only an administrator can grant approval, your user account may need the **Cloud Application Administrator** Entra role to grant the requested delegated permissions. Ask an authorized administrator to grant consent on your behalf, or arrange for that role to be assigned to your account if you are responsible for granting consent. If the role is eligible through PIM, activate it first. This role is needed for granting consent, not for running exports after consent has been granted.

The Microsoft Graph API is the **resource/API** whose delegated permissions are being consented to; **Microsoft Graph PowerShell** is the **client enterprise application** receiving that consent. In a restrictive directory, the signed-in user may also need an Entra directory role that allows reading the relevant user/group data.

If using hidden group memberships, the current script does not request `Member.Read.Hidden`; those memberships are not guaranteed to be included.

### Azure PowerShell sign-in application

`Connect-AzAccount` uses Microsoft's **Microsoft Azure PowerShell** client application for Azure sign-in. The Azure Reader role is assigned to the signed-in user or group at the root management group; it is not assigned to this application.

## Run the export

1. Open PowerShell 7 in the repository root.
2. Run:

   ```powershell
   .\Start-AzureAccessExplorer.ps1
   ```

3. Read the prerequisites printed first. Select or sign in to the Azure account for the intended tenant.
4. If prompted, sign in to Microsoft Graph and approve the requested delegated scopes. Tenant admin consent must already be granted (or be granted by an authorized administrator).
5. The scripts write the compressed JSON exports and open a self-contained HTML report in `.\AccessExplorerReport`.

Connections opened by the script are disconnected when it finishes, including if an export fails. Existing Azure and Microsoft Graph connections reused by the script are left open.

You can choose another output folder by dot-sourcing the script and calling the function:

```powershell
. .\Start-AzureAccessExplorer.ps1
Start-AzureAccessExplorer -OutputPath 'C:\Reports\AzureAccess'
```

## Export scope and limitations

- Azure assignments distinguish eligibility, active time-bound access (including PIM activations), and active permanent access. **Include eligible** and **Include current active** independently control eligibility and active time-bound access; permanent access remains visible. If PIM data is unavailable or matching is ambiguous, duration is shown as **Unknown**, not permanent. Unknown assignments remain visible and are skipped by Bicep export.
- PIM schedule responses queried at the assignment's own scope take precedence over inherited copies returned from child scopes, which can omit activation end times. Conflicting equally authoritative responses are reported as unknown.
- Re-run the estate export after upgrading to obtain assignment IDs, role definition IDs, schedule dates and explicit classifications. Rebuilding an old report cannot recover missing PIM data; older records without an end time are shown as unknown.

- `Export-AzureRoleDefinition` collects built-in roles and queries custom role definitions at each exported management group and subscription scope, then deduplicates them by role definition ID. The signed-in identity must be able to read role definitions at those scopes.
- `Export-AzureEstate` and `Export-AzureRoleDefinition` accept `-ManagementGroupId` to start from a specific management group (and its descendants) instead of all management groups visible to the user. Use the management group ID, not its display name. If listing management groups fails with a `Microsoft.Management/register/action` authorization error, `Export-AzureEstate` stops with instructions for running the exports manually:

  ```powershell
  . .\functions\Export-AzureEstate.ps1; Export-AzureEstate -ManagementGroupId '<management group ID>' -Path '.\AccessExplorerReport\AzureEstate.json.gz'
  . .\functions\Export-AzureRoleDefinition.ps1; Export-AzureRoleDefinition -ManagementGroupId '<management group ID>' -Path '.\AccessExplorerReport\AzureRoleDefinitions.json.gz'
  . .\Update-AzureAccessExplorerReport.ps1; Update-AzureAccessExplorerReport -OutputPath '.\AccessExplorerReport'
  ```

- `Export-EntraDirectory` reads users and groups once, reads each group's direct members and owners, and maps users' direct group memberships from those member lists. It still writes separate user and group exports.
- Microsoft Graph v1.0 has known limitations for some service-principal group members/owners and for groups synchronized from on-premises or created through Exchange. The export cannot include objects the API does not return.
- The report reflects the permissions and tenant data visible to the signed-in identity at export time.

## Microsoft documentation

- [Grant tenant-wide admin consent](https://learn.microsoft.com/entra/identity/enterprise-apps/grant-admin-consent)
- [Microsoft Graph PowerShell authentication](https://learn.microsoft.com/powershell/microsoftgraph/authentication-commands?view=graph-powershell-1.0)
- [Assign Azure roles in the portal](https://learn.microsoft.com/azure/role-based-access-control/role-assignments-portal)
- [Azure Reader built-in role](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/general#reader)
- [Activate Azure resource roles in PIM](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-resource-roles-activate-your-roles)
- [Microsoft Graph: list users](https://learn.microsoft.com/graph/api/user-list?view=graph-rest-1.0)
- [Microsoft Graph: list groups](https://learn.microsoft.com/graph/api/group-list?view=graph-rest-1.0)
- [Microsoft Graph: list group members](https://learn.microsoft.com/graph/api/group-list-members?view=graph-rest-1.0)
- [Microsoft Graph: list group owners](https://learn.microsoft.com/graph/api/group-list-owners?view=graph-rest-1.0)
