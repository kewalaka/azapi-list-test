# This harness tests whether azapi list_unique_id_property correctly handles
# diagnostic settings where log entries use EITHER category OR categoryGroup
# (never both simultaneously).
#
# KEY FINDINGS from initial deployment:
#   1. Azure rejects mixing categoryGroup + individual category in same diag setting
#   2. Azure enforces unique (category, destination) pairs across diag settings per resource
#   3. Storage accounts don't support categoryGroup "allLogs" for logs
#
# Each KV test uses a separate LAW destination to avoid 409 Conflict errors.

resource "azapi_resource" "rg" {
  name      = var.resource_group_name
  type      = "Microsoft.Resources/resourceGroups@2024-03-01"
  location  = var.location
  parent_id = "/subscriptions/${data.azapi_client_config.current.subscription_id}"
}

# Separate LAWs per test to avoid destination conflicts
resource "azapi_resource" "law" {
  for_each = toset(["1", "2", "3", "4"])

  name      = "law-list-test-${each.key}"
  parent_id = azapi_resource.rg.id
  type      = "Microsoft.OperationalInsights/workspaces@2023-09-01"
  location  = var.location

  body = {
    properties = {
      sku = {
        name = "PerGB2018"
      }
      retentionInDays = 30
    }
  }
}

resource "azapi_resource" "keyvault" {
  name      = "kv-list-test-${substr(md5(azapi_resource.rg.id), 0, 6)}"
  parent_id = azapi_resource.rg.id
  type      = "Microsoft.KeyVault/vaults@2023-07-01"
  location  = var.location

  body = {
    properties = {
      sku = {
        family = "A"
        name   = "standard"
      }
      tenantId                  = data.azapi_client_config.current.tenant_id
      enableSoftDelete          = true
      softDeleteRetentionInDays = 7
      accessPolicies            = []
    }
  }
}

resource "azapi_resource" "storage" {
  name      = "stlisttest${substr(md5(azapi_resource.rg.id), 0, 6)}"
  parent_id = azapi_resource.rg.id
  type      = "Microsoft.Storage/storageAccounts@2023-05-01"
  location  = var.location

  body = {
    kind = "StorageV2"
    sku = {
      name = "Standard_LRS"
    }
    properties = {
      accessTier            = "Hot"
      minimumTlsVersion     = "TLS1_2"
      allowBlobPublicAccess = false
    }
  }
}

data "azapi_client_config" "current" {}

# ===========================================================================
# TEST 1: categoryGroup-based logs with composite key → LAW-1
# Verifies allLogs categoryGroup works with the composite key approach.
# ===========================================================================
resource "azapi_resource" "test1_category_group" {
  name      = "diag-test1-catgroup"
  parent_id = azapi_resource.keyvault.id
  type      = "Microsoft.Insights/diagnosticSettings@2021-05-01-preview"

  body = {
    properties = {
      workspaceId = azapi_resource.law["1"].id
      logs = [
        {
          categoryGroup = "allLogs"
          category      = null
          enabled       = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
      metrics = [
        {
          category = "AllMetrics"
          enabled  = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
    }
  }

  ignore_null_property = true

  list_unique_id_property = {
    "properties.logs"    = "categoryGroup, category"
    "properties.metrics" = "category"
  }
  ignore_other_items_in_list = [
    "properties.logs",
    "properties.metrics",
  ]
}

# ===========================================================================
# TEST 2: individual category logs with BROKEN key "categoryGroup" → LAW-2
# categoryGroup is null for individual categories, so azapi can't match.
# EXPECT DRIFT on subsequent plans.
# ===========================================================================
resource "azapi_resource" "test2_broken_key" {
  name      = "diag-test2-broken"
  parent_id = azapi_resource.keyvault.id
  type      = "Microsoft.Insights/diagnosticSettings@2021-05-01-preview"

  body = {
    properties = {
      workspaceId = azapi_resource.law["2"].id
      logs = [
        {
          categoryGroup = null
          category      = "AuditEvent"
          enabled       = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
      metrics = [
        {
          category = "AllMetrics"
          enabled  = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
    }
  }

  ignore_null_property = true

  # DELIBERATELY BROKEN: "categoryGroup" alone fails when category is used
  list_unique_id_property = {
    "properties.logs"    = "categoryGroup"
    "properties.metrics" = "category"
  }
  ignore_other_items_in_list = [
    "properties.logs",
    "properties.metrics",
  ]
}

# ===========================================================================
# TEST 3: individual category logs with CORRECT composite key → LAW-3
# The fix: "categoryGroup, category" handles both forms.
# EXPECT NO DRIFT.
# ===========================================================================
resource "azapi_resource" "test3_composite_key" {
  name      = "diag-test3-composite"
  parent_id = azapi_resource.keyvault.id
  type      = "Microsoft.Insights/diagnosticSettings@2021-05-01-preview"

  body = {
    properties = {
      workspaceId = azapi_resource.law["3"].id
      logs = [
        {
          categoryGroup = null
          category      = "AuditEvent"
          enabled       = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
      metrics = [
        {
          category = "AllMetrics"
          enabled  = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
    }
  }

  ignore_null_property = true

  list_unique_id_property = {
    "properties.logs"    = "categoryGroup, category"
    "properties.metrics" = "category"
  }
  ignore_other_items_in_list = [
    "properties.logs",
    "properties.metrics",
  ]
}

# ===========================================================================
# TEST 4: Multiple individual categories with composite key → LAW-4
# Tests that multiple log entries each with null categoryGroup are matched
# correctly using their distinct category values.
# EXPECT NO DRIFT.
# ===========================================================================
resource "azapi_resource" "test4_multi_category" {
  name      = "diag-test4-multicategory"
  parent_id = azapi_resource.keyvault.id
  type      = "Microsoft.Insights/diagnosticSettings@2021-05-01-preview"

  body = {
    properties = {
      workspaceId = azapi_resource.law["4"].id
      logs = [
        {
          categoryGroup = null
          category      = "AuditEvent"
          enabled       = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        },
        {
          categoryGroup = null
          category      = "AzurePolicyEvaluationDetails"
          enabled       = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
      metrics = [
        {
          category = "AllMetrics"
          enabled  = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
    }
  }

  ignore_null_property = true

  list_unique_id_property = {
    "properties.logs"    = "categoryGroup, category"
    "properties.metrics" = "category"
  }
  ignore_other_items_in_list = [
    "properties.logs",
    "properties.metrics",
  ]
}

# ===========================================================================
# TEST 5 & 6: Multiple diag settings on same storage account
# Two diag settings to different destinations on the same resource.
# Tests the for_each pattern used by the interfaces module.
# EXPECT NO DRIFT on either.
# ===========================================================================
resource "azapi_resource" "test5_storage_law" {
  name      = "diag-test5-storage-law"
  parent_id = azapi_resource.storage.id
  type      = "Microsoft.Insights/diagnosticSettings@2021-05-01-preview"

  body = {
    properties = {
      workspaceId = azapi_resource.law["1"].id
      metrics = [
        {
          category = "Transaction"
          enabled  = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
    }
  }

  ignore_null_property = true

  list_unique_id_property = {
    "properties.metrics" = "category"
  }
  ignore_other_items_in_list = [
    "properties.metrics",
  ]
}

resource "azapi_resource" "test6_storage_self" {
  name      = "diag-test6-storage-self"
  parent_id = azapi_resource.storage.id
  type      = "Microsoft.Insights/diagnosticSettings@2021-05-01-preview"

  body = {
    properties = {
      storageAccountId = azapi_resource.storage.id
      metrics = [
        {
          category = "Transaction"
          enabled  = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
    }
  }

  ignore_null_property = true

  list_unique_id_property = {
    "properties.metrics" = "category"
  }
  ignore_other_items_in_list = [
    "properties.metrics",
  ]
}

# ===========================================================================
# TEST 7 & 8: Storage sub-resource diagnostics
# Demonstrates per-service diagnostics (blob and table).
# In real usage, each would be a separate module call with different
# this_resource_id values.
# EXPECT NO DRIFT.
# ===========================================================================
resource "azapi_resource" "test7_blob_service" {
  name      = "diag-test7-blob"
  parent_id = "${azapi_resource.storage.id}/blobServices/default"
  type      = "Microsoft.Insights/diagnosticSettings@2021-05-01-preview"

  body = {
    properties = {
      workspaceId = azapi_resource.law["1"].id
      logs = [
        {
          categoryGroup = "allLogs"
          category      = null
          enabled       = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
      metrics = [
        {
          category = "Transaction"
          enabled  = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
    }
  }

  ignore_null_property = true

  list_unique_id_property = {
    "properties.logs"    = "categoryGroup, category"
    "properties.metrics" = "category"
  }
  ignore_other_items_in_list = [
    "properties.logs",
    "properties.metrics",
  ]
}

resource "azapi_resource" "test8_table_service" {
  name      = "diag-test8-table"
  parent_id = "${azapi_resource.storage.id}/tableServices/default"
  type      = "Microsoft.Insights/diagnosticSettings@2021-05-01-preview"

  body = {
    properties = {
      workspaceId = azapi_resource.law["1"].id
      logs = [
        {
          categoryGroup = null
          category      = "StorageRead"
          enabled       = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        },
        {
          categoryGroup = null
          category      = "StorageWrite"
          enabled       = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
      metrics = [
        {
          category = "Transaction"
          enabled  = true
          retentionPolicy = {
            days    = 0
            enabled = false
          }
        }
      ]
    }
  }

  ignore_null_property = true

  list_unique_id_property = {
    "properties.logs"    = "categoryGroup, category"
    "properties.metrics" = "category"
  }
  ignore_other_items_in_list = [
    "properties.logs",
    "properties.metrics",
  ]
}
