
## For Windows `git bash`
- Open windows terminal or powershell
- Run the install command
- Close all open terminals
- Note: Open new terminal or vscode session to get `jq` working

```
winget install -e --id jqlang.jq
```

## For Ubuntu
```
sudo apt update
sudo apt install jq
```

---

## Update project caphost

### Option 1: update project caphost

Since updates aren't supported for capability hosts, follow this sequence for configuration changes.

- Delete the existing capability host at project level

```
cd scripts-caphost {if not already}
./0.get_caphost.sh
```

- Wait for deletion to complete

```
cd scripts-caphost {if not already}
./1.delete_caphost.sh
```

- Create a new capability host at project level with the desired configuration

```
cd scripts-caphost {if not already}
./2.recreate_caphost.sh
```

- **Remember** to set the actual values of respective foundry resource. Then, run the .sh files in git bash or ubuntu terminal.

### Option 2: update project caphost

```
cd scripts-caphost {if not already}
./recreate.sh
```

### Option 3: update project caphost for managed child services

```
SUBSCRIPTION_ID="6977----------------------2103" # Set the subscription ID of foundry account
FOUNDRY_RG="rg-stdfoundry"  # Set the resource group of foundry account, e.g. rg-stdfoundry
FOUNDRY_ACCOUNT="aifoundry1231" # Set the name of foundry account, e.g. aifoundry1231
FOUNDRY_PROJECT="project1231"   # Set the name of foundry project, e.g. project1231
API_VERSION="2025-09-01"      # Set the API version to use, e.g. 2025-09-01

BASE="https://management.azure.com/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$FOUNDRY_RG/providers/Microsoft.CognitiveServices/accounts/$FOUNDRY_ACCOUNT/projects/$FOUNDRY_PROJECT"
caphost_name="caphostproj"

echo "== Creating new capability host: $caphost_name =="
CAPHOST_URL="$BASE/capabilityHosts/$caphost_name?api-version=$API_VERSION"

# Create caphost with desired configuration
# Check if caphost is created successfully or still in provisioning state
az rest --method put --url "$CAPHOST_URL" --only-show-errors --output json \
  --body @- <<EOF
{
  "properties": {
    "capabilityHostKind": "Agents"
  }
}
EOF
```

Wait for the project caphost to have provisioning status as `Succeeded`.


### Option 4: update project caphost for BYOR child services

```
SUBSCRIPTION_ID="6977----------------------2103" # Set the subscription ID of foundry account
FOUNDRY_RG="rg-stdfoundry"  # Set the resource group of foundry account, e.g. rg-stdfoundry
FOUNDRY_ACCOUNT="aifoundry1231" # Set the name of foundry account, e.g. aifoundry1231
FOUNDRY_PROJECT="project1231"   # Set the name of foundry project, e.g. project1231
API_VERSION="2025-09-01"      # Set the API version to use, e.g. 2025-09-01

COSMOS_CONN='["aifoundry1231cosmosdb"]' # Set the only one Cosmos DB connection to use, e.g. ["aifoundry1231cosmosdb"]
SEARCH_CONN='["aifoundry1231search"]'   # Set the only one Search connection to use, e.g. ["aifoundry1231search"]
STORAGE_CONN='["aifoundry1231storage"]' # Set the only one Storage connection to use, e.g. ["aifoundry1231storage"]


BASE="https://management.azure.com/subscriptions/$SUBSCRIPTION_ID/resourceGroups/$FOUNDRY_RG/providers/Microsoft.CognitiveServices/accounts/$FOUNDRY_ACCOUNT/projects/$FOUNDRY_PROJECT"
caphost_name="caphostproj"

echo "== Creating new capability host: $caphost_name =="
CAPHOST_URL="$BASE/capabilityHosts/$caphost_name?api-version=$API_VERSION"

# Create caphost with desired configuration
# Check if caphost is created successfully or still in provisioning state
az rest --method put --url "$CAPHOST_URL" --only-show-errors --output json \
  --body @- <<EOF
{
  "properties": {
    "capabilityHostKind": "Agents",
    "threadStorageConnections": $COSMOS_CONN,
    "vectorStoreConnections": $SEARCH_CONN,
    "storageConnections": $STORAGE_CONN
  }
}
EOF
```

Wait for the project caphost to have provisioning status as `Succeeded`.

