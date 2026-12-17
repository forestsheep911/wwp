param(
    [string]$ResourceGroup = "rg-ww-player-cache-dev",
    [string]$ApiAppName = "ca-ww-player-api",
    [string]$StaticAppName = "stapp-ww-player-dev",
    [string]$ContainerEnv = "cae-ww-player-cache-dev",
    [string]$RegistryName = "acrwwcachee9219db7",
    [string]$ImageName = "wwpdw/api",
    [string]$ImageTag = "latest",
    [string]$ApiCpu = "1.0",
    [string]$ApiMemory = "2.0Gi",
    [string]$IdentityName = "id-ww-player-cache-dev",
    [string]$WorkerJobName = "job-ww-cache-worker",
    [string]$KeyVaultName = "kv-wwcache-e9219db7",
    [string]$NotionKeyVaultSecretName = "NOTION-READ-ONLY-TOKEN",
    [string]$NotionContainerSecretName = "notion-token",
    [string]$AdminKeyVaultSecretName = "WWPDW-ADMIN-KEY",
    [string]$AdminContainerSecretName = "wwpdw-admin-key",
    [string]$BailianKeyVaultSecretName = "BAILIAN-API-KEY",
    [string]$BailianContainerSecretName = "bailian-api-key",
    [string]$AliyunAccessKeyIdKeyVaultSecretName = "ALIBABA-CLOUD-ACCESS-KEY-ID",
    [string]$AliyunAccessKeyIdContainerSecretName = "alibaba-cloud-access-key-id",
    [string]$AliyunAccessKeySecretKeyVaultSecretName = "ALIBABA-CLOUD-ACCESS-KEY-SECRET",
    [string]$AliyunAccessKeySecretContainerSecretName = "alibaba-cloud-access-key-secret",
    [string]$AdminKey = $env:WWPDW_ADMIN_KEY,
    [string]$AllowedWebOrigins = $env:WWPDW_ALLOWED_WEB_ORIGINS,
    [string]$PasswordResetFrom = $env:WWPDW_PASSWORD_RESET_FROM,
    [string]$PasswordResetUrl = $env:WWPDW_PASSWORD_RESET_URL,
    [string]$AcsEmailEndpoint = $env:WWPDW_ACS_EMAIL_ENDPOINT,
    [string]$BailianApiKey = $env:BAILIAN_API_KEY,
    [string]$AliyunAccessKeyId = $env:ALIBABA_CLOUD_ACCESS_KEY_ID,
    [string]$AliyunAccessKeySecret = $env:ALIBABA_CLOUD_ACCESS_KEY_SECRET,
    [string]$AliyunOssPocEnabled = $env:ALIYUN_OSS_POC_ENABLED,
    [string]$AliyunOssRegion = $env:ALIYUN_OSS_REGION,
    [string]$AliyunOssBucket = $env:ALIYUN_OSS_BUCKET,
    [string]$AliyunOssEndpoint = $env:ALIYUN_OSS_ENDPOINT,
    [string]$AliyunOssPocObjectKey = $env:ALIYUN_OSS_POC_OBJECT_KEY,
    [string]$AliyunOssSignedUrlMinutes = $env:ALIYUN_OSS_SIGNED_URL_MINUTES,
    [string]$AliyunOssObjectPrefix = $(if ($env:ALIYUN_OSS_OBJECT_PREFIX) { $env:ALIYUN_OSS_OBJECT_PREFIX } else { "wwpdw/prepared" }),
    [string]$AliyunFcRegion = $(if ($env:ALIYUN_FC_REGION) { $env:ALIYUN_FC_REGION } else { "cn-shanghai" }),
    [string]$AliyunFcFunctionName = $(if ($env:ALIYUN_FC_FUNCTION_NAME) { $env:ALIYUN_FC_FUNCTION_NAME } else { "wwpdw-oss-prepare" }),
    [string]$AiSummaryModelPreset = $env:WWPDW_AI_SUMMARY_MODEL_PRESET,
    [string]$AiSummaryModel = $env:WWPDW_AI_SUMMARY_MODEL,
    [string]$BailianBaseUrl = $env:BAILIAN_BASE_URL,
    [string]$NotionLibraryRootPageId = $env:NOTION_LIBRARY_ROOT_PAGE_ID,
    [string]$NotionLibraryDatabaseId = $env:NOTION_LIBRARY_DATABASE_ID,
    [string]$NotionLibraryDataSourceId = $env:NOTION_LIBRARY_DATA_SOURCE_ID,
    [string]$NotionMediaAssetsDatabaseId = $env:NOTION_MEDIA_ASSETS_DATABASE_ID,
    [string]$NotionMediaAssetsDataSourceId = $env:NOTION_MEDIA_ASSETS_DATA_SOURCE_ID,
    [string]$NotionExtrasDatabaseId = $env:NOTION_EXTRAS_DATABASE_ID,
    [string]$NotionExtrasDataSourceId = $env:NOTION_EXTRAS_DATA_SOURCE_ID,
    [string]$StorageAccount = "stwwcachee9219db7",
    [string]$BlobContainer = "cached-videos",
    [string]$QueueName = "cache-jobs",
    [string]$AssetTable = "cacheindex",
    [string]$JobTable = "cachejobs",
    [string]$OssPreparationTable = "osspreparejobs",
    [string]$MemberTable = "membercodes",
    [string]$SearchIndexTable = "movieindex",
    [string]$PersonCatalogTable = "peoplecatalog",
    [string]$WebsitePeopleEnabled = $env:WWPDW_WEBSITE_PEOPLE_ENABLED,
    [string]$TspdtBrowseTable = "tspdtbrowse",
    [string]$AzCli = $(if ($env:WWPDW_AZ_CLI) { $env:WWPDW_AZ_CLI } else { "az" })
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "cloud-config.ps1")
Initialize-CloudParameters -ScriptName $PSCommandPath -BoundParameters $PSBoundParameters
if (-not $WebsitePeopleEnabled) {
    $WebsitePeopleEnabled = Get-CloudConfigValue -Names @("WWPDW_WEBSITE_PEOPLE_ENABLED")
}

$DefaultNotionLibraryDatabaseId = "f47ef878-8acb-4e12-b604-011e95fb1738"
$DefaultNotionMediaAssetsDatabaseId = "9bacb469-eff7-4c92-80bd-8db16838f2e2"

if (-not (Get-Command $AzCli -ErrorAction SilentlyContinue)) {
    throw "Azure CLI command was not found on PATH: $AzCli"
}

$subscriptionId = & $AzCli account show --query id --output tsv
$loginServer = & $AzCli acr show `
    --name $RegistryName `
    --resource-group $ResourceGroup `
    --query loginServer `
    --output tsv

$identity = & $AzCli identity show `
    --name $IdentityName `
    --resource-group $ResourceGroup `
    --output json | ConvertFrom-Json

if (-not $NotionLibraryRootPageId -and $env:PAGE_ID) {
    $NotionLibraryRootPageId = $env:PAGE_ID
}

if (-not $NotionLibraryRootPageId) {
    $NotionLibraryRootPageId = Get-CloudConfigValue -Names @("NOTION_LIBRARY_ROOT_PAGE_ID", "PAGE_ID")
}

if (-not $NotionLibraryDatabaseId) {
    $NotionLibraryDatabaseId = Get-CloudConfigValue -Names @("NOTION_LIBRARY_DATABASE_ID", "NOTION_MEDIA_DATABASE_ID")
}

if (-not $NotionLibraryDataSourceId) {
    $NotionLibraryDataSourceId = Get-CloudConfigValue -Names @("NOTION_LIBRARY_DATA_SOURCE_ID", "NOTION_DATA_SOURCE_ID")
}

if (-not $NotionMediaAssetsDatabaseId) {
    $NotionMediaAssetsDatabaseId = Get-CloudConfigValue -Names @("NOTION_MEDIA_ASSETS_DATABASE_ID")
}

if (-not $NotionMediaAssetsDataSourceId) {
    $NotionMediaAssetsDataSourceId = Get-CloudConfigValue -Names @("NOTION_MEDIA_ASSETS_DATA_SOURCE_ID")
}

if (-not $NotionExtrasDatabaseId) {
    $NotionExtrasDatabaseId = Get-CloudConfigValue -Names @("NOTION_EXTRAS_DATABASE_ID")
}

if (-not $NotionExtrasDataSourceId) {
    $NotionExtrasDataSourceId = Get-CloudConfigValue -Names @("NOTION_EXTRAS_DATA_SOURCE_ID")
}

if (-not $NotionLibraryDatabaseId -and -not $NotionLibraryDataSourceId) {
    $NotionLibraryDatabaseId = $DefaultNotionLibraryDatabaseId
}

if (-not $NotionMediaAssetsDatabaseId -and -not $NotionMediaAssetsDataSourceId) {
    $NotionMediaAssetsDatabaseId = $DefaultNotionMediaAssetsDatabaseId
}

if (-not $AdminKey) {
    $AdminKey = Get-CloudConfigValue -Names @("WWPDW_ADMIN_KEY")
}

if (-not $BailianApiKey) {
    $BailianApiKey = Get-CloudConfigValue -Names @("BAILIAN_API_KEY", "DASHSCOPE_API_KEY")
}

if (-not $AiSummaryModelPreset) {
    $AiSummaryModelPreset = Get-CloudConfigValue -Names @("WWPDW_AI_SUMMARY_MODEL_PRESET")
}

if (-not $AiSummaryModel) {
    $AiSummaryModel = Get-CloudConfigValue -Names @("WWPDW_AI_SUMMARY_MODEL")
}

if (-not $BailianBaseUrl) {
    $BailianBaseUrl = Get-CloudConfigValue -Names @("BAILIAN_BASE_URL", "DASHSCOPE_BASE_URL")
}

if (-not $AliyunAccessKeyId) {
    $AliyunAccessKeyId = Get-CloudConfigValue -Names @("ALIBABA_CLOUD_ACCESS_KEY_ID")
}

if (-not $AliyunAccessKeySecret) {
    $AliyunAccessKeySecret = Get-CloudConfigValue -Names @("ALIBABA_CLOUD_ACCESS_KEY_SECRET")
}

if (-not $AliyunOssPocEnabled) {
    $AliyunOssPocEnabled = Get-CloudConfigValue -Names @("ALIYUN_OSS_POC_ENABLED")
}

if (-not $AliyunOssRegion) {
    $AliyunOssRegion = Get-CloudConfigValue -Names @("ALIYUN_OSS_REGION")
}

if (-not $AliyunOssBucket) {
    $AliyunOssBucket = Get-CloudConfigValue -Names @("ALIYUN_OSS_BUCKET")
}

if (-not $AliyunOssEndpoint) {
    $AliyunOssEndpoint = Get-CloudConfigValue -Names @("ALIYUN_OSS_ENDPOINT")
}

if (-not $AliyunOssPocObjectKey) {
    $AliyunOssPocObjectKey = Get-CloudConfigValue -Names @("ALIYUN_OSS_POC_OBJECT_KEY")
}

if (-not $AliyunOssSignedUrlMinutes) {
    $AliyunOssSignedUrlMinutes = Get-CloudConfigValue -Names @("ALIYUN_OSS_SIGNED_URL_MINUTES")
}

$OmdbSecretUri = "https://$KeyVaultName.vault.azure.net/secrets/OMDB-API-KEY"
$omdbSecretId = & $AzCli keyvault secret show --vault-name $KeyVaultName --name "OMDB-API-KEY" --query id --output tsv
if ($LASTEXITCODE -ne 0 -or -not $omdbSecretId) { throw "OMDB-API-KEY must exist in Key Vault before deployment." }

$workerJob = & $AzCli containerapp job show `
    --name $WorkerJobName `
    --resource-group $ResourceGroup `
    --output json | ConvertFrom-Json

$assignment = & $AzCli role assignment list `
    --assignee $identity.principalId `
    --role "Contributor" `
    --scope $workerJob.id `
    --query "[0].id" `
    --output tsv

if (-not $assignment) {
    Write-Host "Granting API identity permission to start worker job."
    & $AzCli role assignment create `
        --assignee-object-id $identity.principalId `
        --assignee-principal-type ServicePrincipal `
        --role "Contributor" `
        --scope $workerJob.id `
        --output none
}

$image = "$loginServer/$ImageName`:$ImageTag"
$envVars = @(
    "API_PORT=8787",
    "CACHE_BACKEND=azure",
    "CACHE_ASSET_IDLE_TTL_DAYS=7",
    "WWPDW_SEARCH_SOURCE=auto",
    "SEARCH_RESULT_CACHE_TTL_SECONDS=600",
    "SEARCH_RESULT_CACHE_LIMIT=100",
    "SEARCH_INDEX_ENABLED=true",
    "PERSON_CATALOG_BACKEND=azure",
    "SEARCH_INDEX_WRITE_THROUGH=true",
    "SEARCH_INDEX_REFRESH_ON_CACHE=true",
    "SEARCH_INDEX_RESULT_LIMIT=8",
    "SEARCH_INDEX_ENTRY_CACHE_TTL_SECONDS=300",
    "TSPDT_BROWSE_CACHE_TTL_SECONDS=300",
    "OMDB_REQUEST_TIMEOUT_MS=5000",
    "OMDB_LIVE_ENRICH_ENABLED=false",
    "WWPDW_AI_SUMMARY_MODEL_PRESET=spark",
    "WWPDW_AI_SUMMARY_TIMEOUT_MS=45000",
    "POSTER_CACHE_ENABLED=true",
    "POSTER_CACHE_MAX_BYTES=8388608",
    "POSTER_CACHE_MAX_PER_MOVIE=0",
    "MEMBER_DEFAULT_CREDITS=200",
    "MEMBER_PLAYBACK_REPLAY_FREE_HOURS=168",
    "NOTION_SEARCH_PAGE_SIZE=8",
    "NOTION_PARSE_MAX_PAGES=6",
    "NOTION_PARSE_BLOCK_DEPTH=2",
    "NOTION_PARSE_BLOCK_LIMIT=120",
    "NOTION_TITLE_SCAN_LIMIT=120",
    "NOTION_TITLE_MATCH_LIMIT=6",
    "NOTION_LIBRARY_QUERY_LIMIT=300",
    "NOTION_VARIANT_LIMIT=200",
    "NOTION_REQUEST_TIMEOUT_MS=30000",
    "NOTION_SCAN_PAGE_PARSE_TIMEOUT_MS=60000",
    "AZURE_CLIENT_ID=$($identity.clientId)",
    "AZURE_STORAGE_ACCOUNT_NAME=$StorageAccount",
    "AZURE_STORAGE_BLOB_CONTAINER=$BlobContainer",
    "AZURE_STORAGE_QUEUE_NAME=$QueueName",
    "AZURE_STORAGE_ASSET_TABLE=$AssetTable",
    "AZURE_STORAGE_JOB_TABLE=$JobTable",
    "AZURE_STORAGE_OSS_PREPARATION_TABLE=$OssPreparationTable",
    "AZURE_STORAGE_MEMBER_TABLE=$MemberTable",
    "AZURE_STORAGE_SEARCH_INDEX_TABLE=$SearchIndexTable",
    "AZURE_STORAGE_PERSON_CATALOG_TABLE=$PersonCatalogTable",
    "AZURE_STORAGE_TSPDT_BROWSE_TABLE=$TspdtBrowseTable",
    "CACHE_ASSET_LOOKUP_CACHE_TTL_SECONDS=30",
    "AZURE_STORAGE_PLAYBACK_SAS_MINUTES=720",
    "AZURE_STORAGE_POSTER_SAS_MINUTES=1440",
    "AZURE_SUBSCRIPTION_ID=$subscriptionId",
    "AZURE_RESOURCE_GROUP=$ResourceGroup",
    "AZURE_CONTAINER_APP_JOB_NAME=$WorkerJobName",
    "AZURE_CONTAINER_APP_JOB_API_VERSION=2024-03-01"
)

if ($NotionLibraryRootPageId) {
    $envVars += "NOTION_LIBRARY_ROOT_PAGE_ID=$NotionLibraryRootPageId"
}

if ($NotionLibraryDatabaseId) {
    $envVars += "NOTION_LIBRARY_DATABASE_ID=$NotionLibraryDatabaseId"
}

if ($NotionLibraryDataSourceId) {
    $envVars += "NOTION_LIBRARY_DATA_SOURCE_ID=$NotionLibraryDataSourceId"
}

if ($NotionMediaAssetsDatabaseId) {
    $envVars += "NOTION_MEDIA_ASSETS_DATABASE_ID=$NotionMediaAssetsDatabaseId"
}

if ($NotionMediaAssetsDataSourceId) {
    $envVars += "NOTION_MEDIA_ASSETS_DATA_SOURCE_ID=$NotionMediaAssetsDataSourceId"
}

if ($NotionExtrasDatabaseId) {
    $envVars += "NOTION_EXTRAS_DATABASE_ID=$NotionExtrasDatabaseId"
}

if ($NotionExtrasDataSourceId) {
    $envVars += "NOTION_EXTRAS_DATA_SOURCE_ID=$NotionExtrasDataSourceId"
}

$envVars += "OMDB_API_KEY=secretref:omdb-api-key"

if (-not $AllowedWebOrigins) {
    $staticAppHostname = & $AzCli staticwebapp show `
        --name $StaticAppName `
        --resource-group $ResourceGroup `
        --query "defaultHostname" `
        --output tsv 2>$null

    if ($LASTEXITCODE -eq 0 -and $staticAppHostname) {
        $AllowedWebOrigins = "https://$staticAppHostname"
        Write-Host "Using Static Web App origin for API allowlist: $AllowedWebOrigins"
    }
}

if ($AllowedWebOrigins) {
    $envVars += "WWPDW_ALLOWED_WEB_ORIGINS=$AllowedWebOrigins"
} else {
    Write-Warning "WWPDW_ALLOWED_WEB_ORIGINS is empty; browser cookie authentication will fail closed. Set it to the Static Web App origin before deployment."
}
$envVars += "WWPDW_SESSION_IDLE_SECONDS=2592000"
$envVars += "WWPDW_SESSION_ABSOLUTE_SECONDS=7776000"
$envVars += "WWPDW_SESSION_RENEWAL_SECONDS=86400"

if (-not $PasswordResetFrom) {
    $PasswordResetFrom = Get-CloudConfigValue -Names @("WWPDW_PASSWORD_RESET_FROM")
}
if (-not $PasswordResetUrl) {
    $PasswordResetUrl = Get-CloudConfigValue -Names @("WWPDW_PASSWORD_RESET_URL")
}
if ($PasswordResetFrom) {
    $envVars += "WWPDW_PASSWORD_RESET_FROM=$PasswordResetFrom"
}
if ($PasswordResetUrl) {
    $envVars += "WWPDW_PASSWORD_RESET_URL=$PasswordResetUrl"
}
if (-not $AcsEmailEndpoint) {
    $AcsEmailEndpoint = Get-CloudConfigValue -Names @("WWPDW_ACS_EMAIL_ENDPOINT")
}
if ($AcsEmailEndpoint) {
    $envVars += "WWPDW_ACS_EMAIL_ENDPOINT=$AcsEmailEndpoint"
}

if ($AiSummaryModelPreset) {
    $envVars += "WWPDW_AI_SUMMARY_MODEL_PRESET=$AiSummaryModelPreset"
}

if ($AiSummaryModel) {
    $envVars += "WWPDW_AI_SUMMARY_MODEL=$AiSummaryModel"
}

if ($BailianBaseUrl) {
    $envVars += "BAILIAN_BASE_URL=$BailianBaseUrl"
}

if ($AliyunOssPocEnabled) {
    $envVars += "ALIYUN_OSS_POC_ENABLED=$AliyunOssPocEnabled"
}

if ($AliyunOssRegion) {
    $envVars += "ALIYUN_OSS_REGION=$AliyunOssRegion"
}

if ($AliyunOssBucket) {
    $envVars += "ALIYUN_OSS_BUCKET=$AliyunOssBucket"
}

if ($AliyunOssEndpoint) {
    $envVars += "ALIYUN_OSS_ENDPOINT=$AliyunOssEndpoint"
}

if ($AliyunOssPocObjectKey) {
    $envVars += "ALIYUN_OSS_POC_OBJECT_KEY=$AliyunOssPocObjectKey"
}

if ($AliyunOssSignedUrlMinutes) {
    $envVars += "ALIYUN_OSS_SIGNED_URL_MINUTES=$AliyunOssSignedUrlMinutes"
}

$envVars += "ALIYUN_OSS_OBJECT_PREFIX=$AliyunOssObjectPrefix"
$envVars += "ALIYUN_FC_REGION=$AliyunFcRegion"
$envVars += "ALIYUN_FC_FUNCTION_NAME=$AliyunFcFunctionName"
$envVars += "ALIYUN_FC_PREPARE_CONCURRENCY=2"

$existingAppName = & $AzCli containerapp list `
    --resource-group $ResourceGroup `
    --query "[?name=='$ApiAppName'].name | [0]" `
    --output tsv

$exists = [bool]$existingAppName

if ($exists) {
    $existingAppJson = & $AzCli containerapp show `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --output json
    if ($LASTEXITCODE -ne 0) {
        throw "Could not read the existing API Container App configuration."
    }

    $existingApp = $existingAppJson | ConvertFrom-Json
    $existingEnvironment = @($existingApp.properties.template.containers[0].env)
    if (-not $WebsitePeopleEnabled) {
        $WebsitePeopleEnabled = ($existingEnvironment | Where-Object { $_.name -eq "WWPDW_WEBSITE_PEOPLE_ENABLED" } | Select-Object -First 1).value
    }
    $existingContainerSecretNames = @($existingApp.properties.configuration.secrets | ForEach-Object { $_.name })

    $mailSettings = @("WWPDW_ACS_EMAIL_ENDPOINT", "WWPDW_PASSWORD_RESET_FROM", "WWPDW_PASSWORD_RESET_URL")
    foreach ($entry in $existingEnvironment) {
        if ($entry.name -in $mailSettings -and $entry.value -and
            -not ($envVars | Where-Object { $_ -like "$($entry.name)=*" })) {
            $envVars += "$($entry.name)=$($entry.value)"
        }
    }

    # --replace-env-vars removes every omitted variable. Carry all existing secret
    # references into the same revision so authentication and integrations never
    # disappear while the follow-up Key Vault reconciliation runs.
    foreach ($entry in $existingEnvironment) {
        if (-not $entry.secretRef) {
            continue
        }

        $hasBinding = @($envVars | Where-Object { $_ -like "$($entry.name)=*" }).Count -gt 0
        if (-not $hasBinding) {
            $envVars += "$($entry.name)=secretref:$($entry.secretRef)"
        }
    }

    $requiredSecretBindings = @{
        $NotionContainerSecretName = "NOTION_READ_ONLY_TOKEN"
        $AdminContainerSecretName = "WWPDW_ADMIN_KEY"
        $BailianContainerSecretName = "BAILIAN_API_KEY"
        $AliyunAccessKeyIdContainerSecretName = "ALIBABA_CLOUD_ACCESS_KEY_ID"
        $AliyunAccessKeySecretContainerSecretName = "ALIBABA_CLOUD_ACCESS_KEY_SECRET"
    }
    foreach ($containerSecretName in $requiredSecretBindings.Keys) {
        if ($existingContainerSecretNames -notcontains $containerSecretName) {
            continue
        }

        $environmentName = $requiredSecretBindings[$containerSecretName]
        $hasBinding = @($envVars | Where-Object { $_ -like "$environmentName=*" }).Count -gt 0
        if (-not $hasBinding) {
            $envVars += "$environmentName=secretref:$containerSecretName"
        }
    }
}

if ($WebsitePeopleEnabled) {
    $envVars += "WWPDW_WEBSITE_PEOPLE_ENABLED=$WebsitePeopleEnabled"
}

if (-not $exists) {
    Write-Host "Creating API Container App: $ApiAppName"
    & $AzCli containerapp create `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --environment $ContainerEnv `
        --image $image `
        --registry-server $loginServer `
        --registry-identity $identity.id `
        --user-assigned $identity.id `
        --ingress external `
        --target-port 8787 `
        --min-replicas 0 `
        --max-replicas 2 `
        --cpu $ApiCpu `
        --memory $ApiMemory `
        --env-vars $envVars `
        --secrets "omdb-api-key=keyvaultref:$OmdbSecretUri,identityref:$($identity.id)" `
        --tags project=ww-player-cache env=dev managedBy=infra-script component=api `
        --output none
} else {
    Write-Host "Updating API Container App: $ApiAppName"
    & $AzCli containerapp identity assign `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --user-assigned $identity.id `
        --output none

    & $AzCli containerapp registry set `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --server $loginServer `
        --identity $identity.id `
        --output none

    & $AzCli containerapp secret set --name $ApiAppName --resource-group $ResourceGroup --secrets "omdb-api-key=keyvaultref:$OmdbSecretUri,identityref:$($identity.id)" --output none
    if ($LASTEXITCODE -ne 0) { throw "Failed to configure OMDb Key Vault reference." }

    & $AzCli containerapp update `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --image $image `
        --cpu $ApiCpu `
        --memory $ApiMemory `
        --min-replicas 0 `
        --max-replicas 2 `
        --replace-env-vars $envVars `
        --output none
}

if ($LASTEXITCODE -ne 0) {
    throw "API Container App deployment failed."
}

& $AzCli containerapp show `
    --name $ApiAppName `
    --resource-group $ResourceGroup `
    --query "{name:name,provisioningState:properties.provisioningState,fqdn:properties.configuration.ingress.fqdn,image:properties.template.containers[0].image,identityType:identity.type}" `
    --output json

$notionSecretId = & $AzCli keyvault secret show `
    --vault-name $KeyVaultName `
    --name $NotionKeyVaultSecretName `
    --query id `
    --output tsv 2>$null

if ($notionSecretId) {
    $notionSecretUri = $notionSecretId -replace "/[0-9a-fA-F]{32}$", ""
    Write-Host "Attaching Notion read-only token secret reference."

    & $AzCli containerapp secret set `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --secrets "$NotionContainerSecretName=keyvaultref:$notionSecretUri,identityref:$($identity.id)" `
        --output none

    & $AzCli containerapp update `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --set-env-vars "NOTION_READ_ONLY_TOKEN=secretref:$NotionContainerSecretName" `
        --output none
} else {
    Write-Host "Notion Key Vault secret was not found; API will use mock search unless NOTION_READ_ONLY_TOKEN is set another way."
}

$bailianSecretId = & $AzCli keyvault secret show `
    --vault-name $KeyVaultName `
    --name $BailianKeyVaultSecretName `
    --query id `
    --output tsv 2>$null

if (-not $bailianSecretId -and $BailianApiKey) {
    Write-Host "Creating Bailian API key secret reference in Key Vault."
    $tempSecretPath = New-TemporaryFile
    try {
        Set-Content -Path $tempSecretPath -Value $BailianApiKey -NoNewline
        & $AzCli keyvault secret set `
            --vault-name $KeyVaultName `
            --name $BailianKeyVaultSecretName `
            --file $tempSecretPath `
            --output none
    } finally {
        Remove-Item -LiteralPath $tempSecretPath -Force -ErrorAction SilentlyContinue
    }

    $bailianSecretId = & $AzCli keyvault secret show `
        --vault-name $KeyVaultName `
        --name $BailianKeyVaultSecretName `
        --query id `
        --output tsv
}

if ($bailianSecretId) {
    $bailianSecretUri = $bailianSecretId -replace "/[0-9a-fA-F]{32}$", ""
    Write-Host "Attaching Bailian API key secret reference."

    & $AzCli containerapp secret set `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --secrets "$BailianContainerSecretName=keyvaultref:$bailianSecretUri,identityref:$($identity.id)" `
        --output none

    & $AzCli containerapp update `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --set-env-vars "BAILIAN_API_KEY=secretref:$BailianContainerSecretName" `
        --output none
} else {
    Write-Host "Bailian API key secret was not found; AI movie summaries will stay disabled until an AI key is set."
}

$adminSecretId = & $AzCli keyvault secret show `
    --vault-name $KeyVaultName `
    --name $AdminKeyVaultSecretName `
    --query id `
    --output tsv 2>$null

if (-not $adminSecretId -and $AdminKey) {
    Write-Host "Creating WWPDW admin key secret reference in Key Vault."
    $tempSecretPath = New-TemporaryFile
    try {
        Set-Content -Path $tempSecretPath -Value $AdminKey -NoNewline
        & $AzCli keyvault secret set `
            --vault-name $KeyVaultName `
            --name $AdminKeyVaultSecretName `
            --file $tempSecretPath `
            --output none
    } finally {
        Remove-Item -LiteralPath $tempSecretPath -Force -ErrorAction SilentlyContinue
    }

    $adminSecretId = & $AzCli keyvault secret show `
        --vault-name $KeyVaultName `
        --name $AdminKeyVaultSecretName `
        --query id `
        --output tsv
}

if ($adminSecretId) {
    $adminSecretUri = $adminSecretId -replace "/[0-9a-fA-F]{32}$", ""
    Write-Host "Attaching WWPDW admin key secret reference."

    & $AzCli containerapp secret set `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --secrets "$AdminContainerSecretName=keyvaultref:$adminSecretUri,identityref:$($identity.id)" `
        --output none

    & $AzCli containerapp update `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --set-env-vars "WWPDW_ADMIN_KEY=secretref:$AdminContainerSecretName" `
        --output none
} else {
    Write-Host "WWPDW admin key secret was not found; administrator login will reject requests until WWPDW_ADMIN_KEY is set."
}

$aliyunAccessKeyIdSecretId = & $AzCli keyvault secret show `
    --vault-name $KeyVaultName `
    --name $AliyunAccessKeyIdKeyVaultSecretName `
    --query id `
    --output tsv 2>$null

if (-not $aliyunAccessKeyIdSecretId -and $AliyunAccessKeyId) {
    Write-Host "Creating Alibaba Cloud access key ID secret reference in Key Vault."
    $tempSecretPath = New-TemporaryFile
    try {
        Set-Content -Path $tempSecretPath -Value $AliyunAccessKeyId -NoNewline
        & $AzCli keyvault secret set `
            --vault-name $KeyVaultName `
            --name $AliyunAccessKeyIdKeyVaultSecretName `
            --file $tempSecretPath `
            --output none
    } finally {
        Remove-Item -LiteralPath $tempSecretPath -Force -ErrorAction SilentlyContinue
    }

    $aliyunAccessKeyIdSecretId = & $AzCli keyvault secret show `
        --vault-name $KeyVaultName `
        --name $AliyunAccessKeyIdKeyVaultSecretName `
        --query id `
        --output tsv
}

$aliyunAccessKeySecretSecretId = & $AzCli keyvault secret show `
    --vault-name $KeyVaultName `
    --name $AliyunAccessKeySecretKeyVaultSecretName `
    --query id `
    --output tsv 2>$null

if (-not $aliyunAccessKeySecretSecretId -and $AliyunAccessKeySecret) {
    Write-Host "Creating Alibaba Cloud access key secret reference in Key Vault."
    $tempSecretPath = New-TemporaryFile
    try {
        Set-Content -Path $tempSecretPath -Value $AliyunAccessKeySecret -NoNewline
        & $AzCli keyvault secret set `
            --vault-name $KeyVaultName `
            --name $AliyunAccessKeySecretKeyVaultSecretName `
            --file $tempSecretPath `
            --output none
    } finally {
        Remove-Item -LiteralPath $tempSecretPath -Force -ErrorAction SilentlyContinue
    }

    $aliyunAccessKeySecretSecretId = & $AzCli keyvault secret show `
        --vault-name $KeyVaultName `
        --name $AliyunAccessKeySecretKeyVaultSecretName `
        --query id `
        --output tsv
}

if ($aliyunAccessKeyIdSecretId -and $aliyunAccessKeySecretSecretId) {
    $aliyunAccessKeyIdSecretUri = $aliyunAccessKeyIdSecretId -replace "/[0-9a-fA-F]{32}$", ""
    $aliyunAccessKeySecretSecretUri = $aliyunAccessKeySecretSecretId -replace "/[0-9a-fA-F]{32}$", ""
    Write-Host "Attaching Alibaba Cloud OSS signing secret references."

    & $AzCli containerapp secret set `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --secrets `
            "$AliyunAccessKeyIdContainerSecretName=keyvaultref:$aliyunAccessKeyIdSecretUri,identityref:$($identity.id)" `
            "$AliyunAccessKeySecretContainerSecretName=keyvaultref:$aliyunAccessKeySecretSecretUri,identityref:$($identity.id)" `
        --output none
    if ($LASTEXITCODE -ne 0) {
        throw "Could not attach Alibaba Cloud OSS secrets to the API Container App."
    }

    & $AzCli containerapp update `
        --name $ApiAppName `
        --resource-group $ResourceGroup `
        --set-env-vars `
            "ALIBABA_CLOUD_ACCESS_KEY_ID=secretref:$AliyunAccessKeyIdContainerSecretName" `
            "ALIBABA_CLOUD_ACCESS_KEY_SECRET=secretref:$AliyunAccessKeySecretContainerSecretName" `
        --output none
    if ($LASTEXITCODE -ne 0) {
        throw "Could not configure Alibaba Cloud OSS secret environment variables."
    }
} else {
    Write-Host "Alibaba Cloud access keys were not found; the OSS playback POC will stay unavailable."
}
