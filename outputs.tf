output "test_summary" {
  value = <<-EOT
    Test harness deployed. To verify drift behaviour:
    1. Run 'terraform apply' to create all resources
    2. Wait ~1 min for Azure to populate server-side log/metric categories
    3. Run 'terraform plan' and check for drift:

    KV log key tests (each uses a separate LAW):
      Test 1 - categoryGroup logs + composite key    → EXPECT NO DRIFT
      Test 2 - individual category + BROKEN key      → EXPECT DRIFT (proves the bug)
      Test 3 - individual category + composite key   → EXPECT NO DRIFT (the fix)
      Test 4 - multiple individual categories + composite key → EXPECT NO DRIFT

    Storage multi-destination tests:
      Test 5 - storage metrics to LAW                → EXPECT NO DRIFT
      Test 6 - storage metrics to storage account    → EXPECT NO DRIFT

    Storage sub-resource tests:
      Test 7 - blob service logs+metrics             → EXPECT NO DRIFT
      Test 8 - table service individual categories   → EXPECT NO DRIFT

    Result: ONLY Test 2 should show drift. All others should be clean.
  EOT
}

output "cleanup" {
  value = "Run: az group delete -n ${var.resource_group_name} --yes --no-wait"
}
