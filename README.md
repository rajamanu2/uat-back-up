# QuDataUAT Full Metadata Backup

This repository contains a Salesforce Metadata API backup of the `QuDataUAT` sandbox.

- Org alias: `QuDataUAT`
- Org ID: `00DAq00000Eoen0MAB`
- Username: `srishti@simpliigence.com.quat`
- API version: `67.0`
- Backup date: `2026-07-11`
- Generated manifest: `manifest/package.xml`
- Retrieved metadata: `metadata/unpackaged`

The manifest was generated directly from the org and the retrieval completed successfully. Salesforce reported partial retrieval warnings for some standard `ListView` entries that were discoverable but could not be returned. These are platform-generated references rather than local retrieval failures.

This is a metadata/configuration backup. Salesforce business records, Files/Attachments, Chatter content, and other runtime data are not included in a Metadata API retrieval and require a separate data export.

## Refresh command

```powershell
sf project generate manifest --from-org QuDataUAT --include-packages unlocked --output-dir manifest --api-version 67.0
sf project retrieve start --target-org QuDataUAT --manifest manifest/package.xml --target-metadata-dir metadata --unzip --wait 120
```
