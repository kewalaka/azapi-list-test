# azapi list_unique_id_property test harness

Live Azure test harness validating azapi's `list_unique_id_property` and `ignore_other_items_in_list` behaviour for diagnostic settings.

## The problem

Azure diagnostic settings use a list of log and metric objects. When you create a diagnostic setting, Azure silently adds extra entries (disabled categories/metrics) that you didn't specify. Without the right azapi config, Terraform sees these as drift on every plan.

Log entries use **either** `categoryGroup` (e.g. `"allLogs"`) **or** `category` (e.g. `"AuditEvent"`) — the other field is `null`. This makes matching tricky.

## The fix

azapi >= 2.9 solves this with two resource attributes:

```hcl
list_unique_id_property = {
  "properties.logs"    = "categoryGroup, category"   # composite key: joins non-null fields
  "properties.metrics" = "category"
}
ignore_other_items_in_list = [
  "properties.logs",
  "properties.metrics",
]
```

**Critical:** paths are relative to the body JSON content — `"properties.logs"`, NOT `"body.properties.logs"`. The `body.` prefix causes silent failure.

## Test cases

| Test | Scenario | Expected |
|------|----------|----------|
| 1 | `categoryGroup = "allLogs"` + composite key | No drift |
| 2 | individual `category` + **broken** key (`"categoryGroup"` only) | **Drift** (null field can't match) |
| 3 | individual `category` + composite key | No drift |
| 4 | all KV categories explicitly listed + composite key | No drift |
| 5 | storage account metrics → Log Analytics Workspace | No drift |
| 6 | storage account metrics → storage account itself | No drift |
| 7 | blob service logs + metrics | No drift |
| 8 | table service individual log categories | No drift |

Test 2 is the **negative control** — it proves the bug. All others should be clean after a converged apply.

## Key findings from live testing

- Storage accounts don't support `categoryGroup = "allLogs"` — only named categories work
- Azure rejects mixing `categoryGroup` and individual `category` entries in the same diagnostic setting
- Azure enforces unique (category, destination) pairs per resource — separate LAWs per test to avoid 409 conflicts
- The `"categoryGroup, category"` composite key handles both log forms: azapi joins non-null values to build the identifier

## Usage

```bash
az login
terraform init
terraform apply

# Wait ~60s for Azure to populate server-side categories, then:
terraform plan  # Only test2_broken_key should show drift
```

## Cleanup

```bash
terraform destroy
# or fast:
az group delete -n rg-azapi-list-test --yes --no-wait
```

## Requirements

- azapi provider >= 2.9.0
- Azure subscription with appropriate permissions
