# Superseded decision on offline use

The current contract is [01 · Online ledger](01-online-ledger.md). Authentication and a successful server read are required before entering the financial app. No financial operation can be saved for later offline delivery.

This path remains for references in older code and design notes. The [former offline rules](https://github.com/vfyuj/cashew-selfhosted/blob/f5b20e83b3c4b6665389f232c940b7a3ace1d6b6/specs/01-local-first-invariant.md) explain why unsent device records may exist. Preserve those records during [migration](10-backups-and-recovery.md#initial-migration).
