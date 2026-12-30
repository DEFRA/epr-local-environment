# EPR local environment

You will need to authenticate against Azure via the command line.

Select the `AZD-RWD-DEV1` subscription.

```
az account set --subscription "AZD-RWD-DEV1"
```

Then log into the container registry via:

```
az acr login --name devrwdinfac1401
```

## Secrets

Copy the `.env.example` file as `.env` and collect the secrets from a colleague.

## Service profiles

The following profiles are available:

- paycal
- prn
- packaging
- obligations
- submit-data

## Start again from a clean slate

To throw away all local data and start fresh, run this from the root of this repo. It stops every profile's containers and deletes the stack's volumes:

```
docker compose --profile '*' down --volumes --remove-orphans
```

This deletes the SQL Server, MongoDB, Postgres and Azurite data, so the next `up` runs every migration, restore and seed again. That is slower but avoids errors left by old data. It does not delete images, and anything else in Docker on your machine is untouched.

## Time shift

To run services that have time shift capability, you can include an additional profile with `timeshift-` as a prefix to the profile name you're attempting to run. This will include applicable overrides so service(s) can be started at a specific datetime. For example:

```
docker compose -f compose.yml -f compose.timeshift.yml --profile packaging --profile timeshift-packaging up -d --build
```

See your .env file for `TIMESHIFT_DATETIME` and the default value applicable service(s) will be started at.

Note the inclusion of `--build` with the above command to force use of the correct container if the tag version is being overridden.

Then to stop:

```
docker compose -f compose.yml -f compose.timeshift.yml --profile packaging --profile timeshift-packaging down -v --remove-orphans
```

### Time shift needs the mock B2C

Sign-in breaks under time shift unless you add the [mock B2C](#mock-b2c) overlay:

```
docker compose -f compose.yml -f compose.b2cmock.yml -f compose.timeshift.yml --profile packaging --profile timeshift-packaging up -d --build
```

Without it you get `NotTimeValid` and `IDX20803: Unable to obtain configuration from '...b2clogin.com/.../.well-known/openid-configuration'`. The time-shifted container validates the real `b2clogin.com` certificate against its faked clock, and that certificate is only valid for the ~3 month window around the real date that Microsoft last renewed it in — so any `TIMESHIFT_DATETIME` outside that window fails the TLS handshake before a token is ever issued. `AzureADB2C__ValidateTokenLifetime: false` does not help; it relaxes token lifetime, not the handshake.

### PRN backend

The PRN backend (`epr-prn-common-backend`) works out which notes can be accepted into a year from the date, so it is
shifted with the same `TIMESHIFT_DATETIME` under the `timeshift-prn`, `timeshift-packaging` and `timeshift-obligations`
profiles, using a small `libfaketime` image built on top of the registry image. `TIMESHIFT_DATETIME` and
`OBLIGATIONS_STARTUP_UTC_TIMESTAMP_OVERRIDE` should name the same moment, or the frontends and the backend disagree
about which year a December waste note can go into.

### Obligations frontend

The obligations frontend shifts its own UI clock instead, so it needs neither the mock B2C nor a rebuilt image. Use the `obligations` and `timeshift-obligations` profiles (for example to see the December waste "choose year" page) and set `OBLIGATIONS_STARTUP_UTC_TIMESTAMP_OVERRIDE` in `.env` to an RFC 3339 timestamp (default `2026-12-15T12:00:00Z`). Seed the December waste PRNs with `compose/epr-prn-common-backend-migrations/apply-extra-prn-scenarios.sh`:

```
docker compose -f compose.yml -f compose.timeshift.yml --profile obligations --profile timeshift-obligations up -d
```

Only the frontend's date-dependent UI logic is shifted; sign-in, sessions and the backend services keep the real date.

## Mock B2C

[`compose.b2cmock.yml`](compose.b2cmock.yml) swaps Azure AD B2C for a local mock ([`mocks/B2CMock`](mocks/B2CMock)). Use it with the `packaging`, `obligations`, `regulator` or `submit-data` profile, with or without time shift:

```
docker compose -f compose.yml -f compose.b2cmock.yml --profile packaging up -d --build
```

- **No Azure VPN needed** to sign in, and no dev B2C account to borrow.
- Signing in shows a picker at `https://localhost:8443` listing every seeded account. Set `B2CMOCK_AUTO_SELECT_USER_ID` in your `.env` to a `userId` from [`mocks/B2CMock/users.json`](mocks/B2CMock/users.json) to skip the picker and sign straight in as that user.
- Tokens are really RS256-signed and carry a seeded account's `UserId` as `oid`/`sub`, so `epr-facade-account-microservice` and the other APIs go on validating them for real against the real seeded organisations — see [Seeded users](#seeded-users-packaging-profile). Nothing downstream is stubbed.
- For packaging and obligations, only `AzureADB2C__Instance` is repointed. Domain, policy and every `ClientId` stay as they are. The regulator profile's `ClientId`s normally come from `.env`, so the overlay swaps them for fixed local ones the mock knows about, and that profile then needs none of its B2C secrets.
- The Node frontends (both `waste-obligations-frontend` instances, `waste-packaging-regulators-fe` and `waste-regulator-dashboard-fe`) sign in through the mock too, with no `/etc/hosts` entry: they send the browser to `https://localhost:8443`, and a small forwarder in each container ([`forwarder.mjs`](compose/b2c-mock/forwarder.mjs)) passes the container's own token calls on to `b2c-mock`.
- Like real B2C, the mock remembers who signed in (a `b2cmock_sso` cookie on `localhost:8443`), so following a link from packaging to the obligations frontend signs straight in without the picker. Signing out, or a request with `prompt=login`, shows the picker again.
- The picker includes a Regulator Admin for each nation and a Regulator Basic in England; see [Seeded regulator users](#seeded-regulator-users). Producer accounts are refused by the regulator frontends, which is useful for testing that.

To edit the list of users offered, change `mocks/B2CMock/users.json` and restart `b2c-mock` — it is mounted, not baked into the image.

`mocks/B2CMock/signing-key.pem` is committed on purpose. Relying parties cache the JWKS for hours, so a key regenerated on every restart would make them reject tokens with `IDX10503` until they were restarted too. It is a local-development key, no more sensitive than the dev certificate keys already committed under `compose/certs`.

## Migrations

The Dockerfile for migrations is unchanged, however, a different `run-migrations.sh` script is included in this repo.

The seeding process is also included here if needed so specific local environment data can be loaded.

## Alternative builds

The `main-latest` tag is used by default, therefore whatever has been built last from the main branch. To run something else, either choose a different image tag or build the service from your local clone.

### Override image tag

You can override the image tag used as follows.

Find the variable name of the service you want to override from the compose.yml.

Example:

```
epr-calculator-api:
    pull_policy: always
    image: devrwdinfac1401.azurecr.io/eprcalculatorapirepository:${EPR_CALCULATOR_API:-main-latest}
```

Set the `EPR_CALCULATOR_API` variable in your .env file to the image tag you require, which can be found in ADO:

```
EPR_CALCULATOR_API_=image-tag-name-to-use
```

Then start the services.

Multiple varibles can be specified if needed for each service you want to override.

### Build services from local source

Each file in [`compose/source-build/`](compose/source-build) is named after a repo and builds that repo's services from a sibling clone (`../<repo>`) instead of pulling their published images. There is one for every repo the stack pulls an image from. Add one `-f` per repo you want built:

```
docker compose -f compose.yml -f compose.b2cmock.yml \
  -f compose/source-build/waste-regulator-case-management.yml \
  -f compose/source-build/waste-packaging-regulators-fe.yml \
  --profile regulator up -d --build
```

The build uses whatever is checked out in the clone, including uncommitted changes. To stop typing the files, list them in your `.env`, separated by `:`, and Compose uses them for every command:

```
COMPOSE_FILE=compose.yml:compose.b2cmock.yml:compose/source-build/waste-regulator-case-management.yml:compose/source-build/waste-packaging-regulators-fe.yml
```

- A repo's file covers all of its services. For example, `epr-prn-common-backend.yml` builds the API and its migrations, and `waste-obligations-frontend.yml` builds both frontend instances.
- Migrations images are built from the `migrations.sql` committed in the repo.
- `epr-regulator-facade` is built from the `epr-regulator-service-facade` clone.
- Seven .NET repos pass a `PAT` build argument into `NuGet.Config` for DEFRA's Azure DevOps package feed. They take it from `EPR_NUGET_PAT` in your `.env`, and default to the Dockerfiles' own `localhost`. Set it if restoring packages fails with 401.
- If you add a service to `compose.yml`, add it to its repo's file too.

### Build services from local source (zsh)

The `eprlocalenv` zsh function can start a profile while building selected services from sibling source repositories, rather than pulling those services' published images. It expects this repository and each source repository to have the same parent directory, for example:

```
github/
├── epr-local-environment/
└── waste-obligations-frontend/
```

Add the following to your `~/.zshrc`, then run `source ~/.zshrc`. This is a function rather than a shell alias because it accepts a profile, an action and optional service names.

```zsh
typeset -A eprlocalenv_targets eprlocalenv_contexts eprlocalenv_dockerfiles
eprlocalenv_targets=(
  waste-obligations-frontend production
)
eprlocalenv_contexts=(
  epr-common-data-api src
)
eprlocalenv_dockerfiles=(
  epr-common-data-api EPR.CommonDataService.Api/Dockerfile
)

eprlocalenv() {
  if (( $# < 2 )); then
    print -u2 'Usage: eprlocalenv <profile> <up|down> [service ...]'
    return 2
  fi

  local profile=$1 action=$2 env_root service source_dir context dockerfile target database_ref
  shift 2

  env_root=$(git rev-parse --show-toplevel 2>/dev/null) || return 2
  [[ -f "$env_root/compose.yml" ]] || {
    print -u2 'Run eprlocalenv from the epr-local-environment repository.'
    return 2
  }

  case "$action" in
    up)
      if (( $# == 0 )); then
        docker compose -f "$env_root/compose.yml" \
          --profile "$profile" up -d --build --wait
        return
      fi

      for service in "$@"; do
        source_dir="${env_root%/*}/$service"
        if [[ "$service" == epr-data-sqldb ]]; then
          [[ -f "$source_dir/Database.sqlproj" ]] || {
            print -u2 -- "Expected database checkout at: $source_dir"
            return 2
          }
          database_ref=$(git -C "$source_dir" symbolic-ref --short HEAD) || {
            print -u2 -- "Check out a branch in: $source_dir"
            return 2
          }
          continue
        fi
        context="$source_dir/${eprlocalenv_contexts[$service]:-.}"
        dockerfile=${eprlocalenv_dockerfiles[$service]:-Dockerfile}
        [[ -f "$context/$dockerfile" ]] || {
          print -u2 -- "Expected Dockerfile at: $context/$dockerfile"
          return 2
        }
      done

      {
        print 'services:'
        for service in "$@"; do
          source_dir="${env_root%/*}/$service"
          if [[ "$service" == epr-data-sqldb ]]; then
            print '  synapse-source-sync:'
            print '    volumes:'
            print "      - \"$source_dir:/local-source:ro\""
            print '    environment:'
            print '      SOURCE_URL: /local-source'
            print "      SOURCE_REF: \"$database_ref\""
            print '      GIT_CONFIG_COUNT: "1"'
            print '      GIT_CONFIG_KEY_0: safe.directory'
            print '      GIT_CONFIG_VALUE_0: /local-source'
            print '  synapse-sqlserver-restore:'
            print '    environment:'
            print '      SCHEMA_SET: full'
            print "      SOURCE_REF: \"$database_ref\""
            continue
          fi
          context="$source_dir/${eprlocalenv_contexts[$service]:-.}"
          dockerfile=${eprlocalenv_dockerfiles[$service]:-Dockerfile}
          target=${eprlocalenv_targets[$service]}

          print "  $service:"
          print "    image: local/$service:dev"
          print "    pull_policy: build"
          print "    build:"
          print "      context: \"$context\""
          print "      dockerfile: \"$dockerfile\""
          [[ -n "$target" ]] && print "      target: $target"
        done
      } | docker compose -f "$env_root/compose.yml" -f - \
        --profile "$profile" up -d --build --wait
      ;;

    down)
      if (( $# == 0 )); then
        docker compose -f "$env_root/compose.yml" \
          --profile "$profile" down
      else
        docker compose -f "$env_root/compose.yml" \
          --profile "$profile" down "$@"
      fi
      ;;

    *)
      print -u2 'Action must be up or down.'
      return 2
      ;;
  esac
}
```

Examples:

```zsh
# Start the profile with its normal registry images.
eprlocalenv obligations up

# Start the full profile, building this service from ../waste-obligations-frontend.
eprlocalenv obligations up waste-obligations-frontend

# Build multiple selected services from their sibling source folders.
eprlocalenv obligations up waste-obligations-frontend waste-obligations

# Build both APIs from their checked-out branches and restore the database checkout.
eprlocalenv obligations up epr-common-data-api waste-submit-reg-packaging-api epr-data-sqldb

# Stop the profile while retaining database and emulator data.
eprlocalenv obligations down

# Remove the profile and all of its Compose volumes (a destructive full reset).
eprlocalenv obligations down --volumes --remove-orphans
```

The services supplied to `up` choose which images are built locally; they do not limit which services in the profile are started. `pull_policy: build` prevents Docker Compose from pulling those service images, although Docker may still pull base images named in a source Dockerfile's `FROM` instruction.

The no-argument `down` form intentionally retains volumes. This keeps the local SQL Server and
emulator state, and avoids the expensive reinitialisation caused by `down --volumes`. Use the second
form only when a clean local state is required.

The `eprlocalenv_contexts` and `eprlocalenv_dockerfiles` maps describe services whose build context or Dockerfile differs from the repository root. `epr-data-sqldb` is a special source target: it selects the checked-out branch from the sibling repository and uses the existing Synapse source sync and full restore. The sync copies committed branch content; commit SQL changes before starting. Switching source revisions or schema sets requires a fresh database, and the restore refuses to overwrite an existing one. See the [restore README](./compose/synapse-sqlserver-restore/README.md).

The `eprlocalenv_targets` map is only needed for Dockerfiles whose normal runtime image is not their final build stage. `waste-obligations-frontend` uses its `production` stage so that the local image matches the runtime image rather than its final `integration` stage.

## Specific service profile instructions

### paycal

Obtain the necessary secrets.

To start:

```
docker compose --profile paycal up -d
```

Once started, access the system via https://localhost:5294 and you can login with your @onmicrosoft account. If login fails then compare with a colleague who can log in as you may need adding to an Azure group.

By default a calculator run reads the 2026 organisations and POMs seeded by [`compose/epr-calculator-api-migrations/seed.sql`](compose/epr-calculator-api-migrations/seed.sql). To feed it from the real Synapse in Azure instead, through `epr-common-data-api`, add [`compose.synapse.yml`](compose.synapse.yml). It needs the Azure VPN, `az login` and `EprCommonDataApi__ConnectionStrings__SynapseDatabase` set in `.env`:

```
docker compose -f compose.yml -f compose.synapse.yml --profile paycal up -d
```

To stop:

```
docker compose --profile paycal down
```

To remove all, append `-v --remove-orphans`

### prn

Obtain the necessary secrets.

To start:

```
docker compose --profile prn up -d
```

Note that service `epr-common-data-api` uses the Azure CLI to retrieve an access token via the `token-provider` service for Synapse.

Connection strings are authenticated via Active Directory, and services running via Docker cannot access the local AZ creds of the user, therefore a different approach was used.

You will need the initial connection string pointing to Synapse in Azure and then it will be augmented with the access token retrieved from the `token-provider`.

Further access token files can be retrieved as needed should additional services join the local environment.

You will need to be on the Azure VPN when running this profile.

To stop:

```
docker compose --profile prn down
```

To remove all, append `-v --remove-orphans`

### packaging

Obtain the necessary secrets.

To start:

```
docker compose --profile packaging up -d
```

Once started, access the system via https://localhost:7084/report-data and it will prompt to login.

Obtain a dev login account from a colleague.

If you get into a redirect cycle on login that you cannot break out of then your previous session cookie might be invalid. Visit https://localhost:7084/admin/health and remove all cookies, then try again.

You will need to be on the Azure VPN when running this profile, and a dev login account from a colleague — unless you add the [mock B2C](#mock-b2c) overlay, which replaces sign-in with a picker over the seeded accounts and needs neither.

To stop:

```
docker compose --profile packaging down
```

To remove all, append `-v --remove-orphans`

#### Antivirus scanning

File uploads (`epr-pom-api-web`) are scanned via a local stand-in for the real "Trade Antivirus API": `trade-antivirus-mock` (source at `mocks/TradeAntivirusApi.Mock`). It accepts the uploaded file, then asynchronously publishes a scan result onto the `defra.epr.antivirus.scanresult.local` Service Bus topic, which `epr-anti-virus-function-app` consumes to update the submission status (same as the real production flow, minus the actual scanning).

- By default every upload is reported as clean (`Success`) after ~1 second.
- To exercise the "virus found" path, name the uploaded file so it contains `virus` (case-insensitive), e.g. `test-virus-file.csv` — the mock will report `Quarantined` instead, and the submission status should show the antivirus-failure outcome.
- The match pattern and scan delay are configurable via the `VirusFilenamePattern` / `ScanDelaySeconds` environment variables on `trade-antivirus-mock` in `compose.yml`.

Once a registration file passes the antivirus check, `epr-registration-validation-function-app` picks it up (via the same Service Bus flow) to run CSV row validation and post the final result back to submission status — this is what clears the "uploading organisation details" spinner page in the frontend. Both this and the antivirus function need the stack's self-signed dev cert trusted inside their containers (see the `init-container.sh` mount on each service) since they call `epr-pom-api-submission-status` over HTTPS.

#### Registration fee calculation

On submit, `epr-pom-api-submission-status` publishes a `RegistrationSubmittedForFeesCalculation` message onto the `defra.epr.pom.registrationsubmittedforfeescalculation.local` Service Bus topic (self-provisioned at startup — see `ServiceBus:AdminConnectionString`, which needs the emulator's management port, `asb-backend:5300`, not the AMQP endpoint). `epr-payment-service` subscribes to this topic, reads the submitted CSV from blob storage, and stores the fee-calculation snapshot in its own SQL Server database (migrated by `epr-payment-service-migrations`, same `sqledge` instance used elsewhere).

The frontend/facade read that snapshot via `epr-payment-facade`, which proxies to `epr-payment-service` using a `TokenAuthorizationHandler` that calls `DefaultAzureCredential` for service-to-service auth in Release builds. Since there's no real Azure AD app-to-app credentials or managed identity available locally, `managed-identity-mock` (source at `mocks/ManagedIdentityMock`) stands in for Azure's managed-identity token endpoint: `epr-payment-facade` points at it via the App Service-style `IDENTITY_ENDPOINT`/`IDENTITY_HEADER` env vars, which `DefaultAzureCredential`'s `ManagedIdentityCredential` picks up automatically instead of trying (and timing out against) the real IMDS endpoint. The issued token is a fixed placeholder string, not a real JWT — this only works because `epr-payment-service` never validates the bearer token it receives. Verified directly: ran `DefaultAzureCredential.GetTokenAsync` against the mock standalone and confirmed it returns a token instead of throwing `CredentialUnavailableException`.

#### Local Cosmos DB (submission data)

`epr-pom-api-submission-status` no longer connects to the real cloud Cosmos DB account — `cosmosdb-emulator` (the same `azure-cosmos-emulator:vnext-preview` image this repo's own integration tests use) runs locally instead, with `cosmosdb-emulator-init` (source at `mocks/CosmosDbInit`) creating the database and containers on startup.

- Data Explorer UI: `http://localhost:1234`.
- The emulator's self-signed cert is handled via `Database__IgnoreCertificateErrors: true` — an escape hatch already built into the app for exactly this case, so no cert-trust dance is needed here (unlike the antivirus/registration-validation functions above).
- All four containers defined in the app's EF Core model (`SubmissionContext.cs`) are created: `Submissions`, `SubmissionEvents`, `ProducerValidationErrors`, `ProducerValidationWarnings` — including the Producer/POM validation error/warning containers, which the registration flow this stack is set up to test doesn't exercise, but are ready if needed.
- If you ever see `Connection refused (127.0.0.1:8081)` from a client after its first successful call, check `GATEWAY_PUBLIC_ENDPOINT` on `cosmosdb-emulator` — it must match the hostname other containers use to reach it, or the emulator's Gateway-mode responses point clients back at its own loopback address.

#### Validation data API (organisation checks during submission)

`epr-backend-account-validationdata-api` is the Function App the submit-data flows call to check
uploaded rows against real organisation data in `EprBackendAccountMicroservice`. It is published on
`http://localhost:7076` so you can call it directly while debugging:

```
curl http://localhost:7076/api/health
curl http://localhost:7076/api/company-details/165282
```

All endpoints are anonymous — no function key. Which service calls what, and what switches it on:

| Endpoint | Called by | Enabled by |
|---|---|---|
| `GET organisation/{guid}` | check-splitter | `ValidationDataApi__IsEnabled` |
| `GET organisation/{guid}/members/{schemeGuid}` | check-splitter | `ValidationDataApi__IsEnabled` |
| `POST organisations` | check-splitter | `ValidationDataApi__IsEnabled` |
| `POST subsidiary-details` | producer-validation, registration-validation | `EnableSubsidiaryValidationPom` / `EnableSubsidiaryValidation` |
| `GET company-details/{referenceNumber}` | registration-validation | `EnableCompanyDetailsValidation` |
| `GET company-details/{referenceNumber}/compliance-scheme/{guid}` | registration-validation | `EnableCompanyDetailsValidation` |
| `GET company-details-by-producer/{guid}` | registration-validation | `EnableCompanyDetailsValidation` |
| `POST company-details` | registration-validation | `EnableCompanyDetailsValidation` |

Two of those key off the organisation's **GUID** (`organisation/{id}`, `company-details-by-producer/{id}`)
while the `company-details` routes key off its **6-digit reference number**. Passing the wrong kind
returns a 404 that reads like missing data rather than a bad request. The two POST endpoints need a
wrapper object — `{"ReferenceNumbers":[…]}` and `{"SubsidiaryOrganisationDetails":[…]}` — a bare
array returns a 500.

None of the consuming services set `CompanyDetailsApi__ClientId` / `ValidationDataApi__ClientId`, and
they shouldn't: their authorisation handlers only reach for `DefaultAzureCredential` when that value
is non-empty, which would fail against this anonymous-auth container.

**What seed data has to look like for a file to validate.** With `EnableCompanyDetailsValidation` on,
every row of an uploaded company-details file is checked against the accounts DB:

- `organisation_id` must equal an `Organisations.ReferenceNumber` — reachable from the submitting
  organisation, i.e. its own row for a direct producer, or a member linked through
  `OrganisationsConnections` + `SelectedSchemes` for a compliance scheme. A row that doesn't resolve
  fails with error **882**.
- `companies_house_number` must equal that organisation's `CompaniesHouseNumber`, or the row fails
  with error **861**. Rows carrying a `subsidiary_id` are exempt from this check, as are
  unincorporated `organisation_type_code` values (sole trader, partnership, co-operative, etc.).
- With `EnableSubsidiaryValidation` on, each `subsidiary_id` must exist as an organisation and have
  an active `OrganisationRelationships` row pointing at the parent named in the same CSV row —
  otherwise errors **883**/**884**/**885** (**70**/**71**/**72** in the POM flow).

This is why the seeded organisation reference numbers have to match the ids in the seeded CSVs; see
the note under the POP QUEST LTD section below.

### obligations

Obtain the necessary secrets (including from Key Vault or a teammate).

#### waste-obligations-frontend sign-in

Sign-in uses Azure AD B2C, then calls **epr-backend-account-microservice** (`GET /api/users/user-organisations`) to load the user. In this stack the account API runs in Development without JWT validation; the frontend still requests a bearer token via client credentials.

| Service | Local URL |
| --- | --- |
| waste-obligations-frontend (Docker HTTP) | http://localhost:8008 |
| waste-obligations-frontend (HTTPS proxy) | https://localhost:8010 |
| packaging-waste-proxy (HTTP) | http://localhost:8013 |
| packaging-waste-proxy (HTTPS) | https://localhost:8015 |
| epr-backend-account-microservice | http://localhost:8003/api/ |
| waste-organisations | http://localhost:8006 |
| waste-obligations | http://localhost:8007 |
| waste-obligations-notifications | http://localhost:8016 (`/health`, `/health/all`) |
| wiremock | http://localhost:9090 |
| Floci (SNS/SQS emulator) | http://localhost:4566 |

**Docker (packaged frontend):** set in `.env`:

- `WasteObligationsFrontend__AzureAdB2C__ClientId`
- `WasteObligationsFrontend__AzureAdB2C__ClientSecret`

OAuth for the backend account API is wired in `compose.yml` to **Wiremock** (`BACKEND_ACCOUNT_API_OAUTH_TOKEN_ENDPOINT=http://wiremock/oauth2/v2.0/token`) — no MO-119 secret is required for Docker.

Use **https://localhost:8010** (HTTPS proxy) for the packaging-linked app and B2C redirect — not port 8008. Register `https://localhost:8010/signin-oidc` and `https://localhost:8010/signed-out` on the B2C app registration if they are not already present.

The `waste-obligations-frontend-isolated` variant runs only behind `packaging-waste-proxy` and has distinct session, CSRF and OAuth-state cookie names, so it does not interfere with the packaging-linked frontend. It has no host port mappings; access it only at **https://localhost:8015/manage-recycling-obligations**. Register `https://localhost:8015/manage-recycling-obligations/signin-oidc` with Azure AD B2C.

With the [mock B2C](#mock-b2c) overlay, both instances sign in through the mock at `https://localhost:8443`; no `/etc/hosts` entry is needed.

**npm run dev:** start the obligations profile, then configure [waste-obligations-frontend/.env.example](https://github.com/DEFRA/waste-obligations-frontend/blob/main/.env.example) in that repo:

- Set `AZURE_AD_B2C_CLIENT_SECRET` (same B2C app as Docker).
- For backend account OAuth, either use Wiremock (`BACKEND_ACCOUNT_API_OAUTH_TOKEN_ENDPOINT=http://localhost:9090/oauth2/v2.0/token` with the client id/secret from `compose.yml`) or real MO-119 Azure credentials (`BACKEND_ACCOUNT_API_OAUTH_CLIENT_ID` / `BACKEND_ACCOUNT_API_OAUTH_CLIENT_SECRET`).

Stop the packaged frontend containers so port 8010 is free for the dev server:

```bash
docker compose --profile obligations stop waste-obligations-frontend waste-obligations-frontend-proxy
```

The B2C user's `oid`/`sub` must match a seeded account `UserId` — see [Seeded users](#seeded-users-packaging-profile).

To start:

```
docker compose --profile obligations up -d
```

#### waste-obligations-notifications

Consumes the Waste Obligations analytics events and turns compliance-declaration submissions into email commands
(port 8016). The one-shot `waste-obligations-notifications-init` service (`compose/init-floci-notifications.sh`, this
profile only) provisions its queues in Floci:

- `waste_obligations_notifications_analytics_events_queue`, subscribed to `waste_obligations_analytics_events` with raw
  message delivery (the service needs it), with `…-deadletter` after 3 receives (the CDP convention);
- `waste_obligations_notifications_commands.fifo`, with `waste_obligations_notifications_commands_dlq.fifo` after 3
  receives.

Locally:

- **No email is sent by default.** Notify is Wiremock (it also answers the Notify health check,
  `compose/wiremock/mappings/govuk-notify-templates.json`), and every command before the 2100 cutover is recorded as
  `delivery-suppressed`. To try a real send, set `GovukNotify__ApiKey` to a Notify test key,
  `WasteObligationsNotifications__Notify__BaseAddress=https://api.notifications.service.gov.uk` and
  `EmailDeliveryCutoverUtc` to a past date in `.env` (see `.env.example`).
- **One cutover for both services.** waste-obligations emails declaration actions before the cutover and
  notifications emails those at or after it, so both read the same `EmailDeliveryCutoverUtc` (default
  `2100-01-01T00:00:00Z`: waste-obligations sends, notifications suppresses). Set it once in `.env`; a different value
  in each would send some emails twice or not at all. It must be a UTC timestamp (`Z`); waste-obligations and
  notifications fail to start on anything else. Recreate both services after changing it.
- **Reaching waste-obligations.** The service reads declarations only over https or loopback http, and checks this at
  start-up. The `waste-obligations-notifications-net` forwarder shares its network with the service, so
  `http://localhost:8090` reaches `waste-obligations:8080`; it also publishes the service's port. waste-obligations has
  a read-only `waste-obligations-notifications` API client for it. If you recreate the forwarder on its own, recreate
  the service with it:
  `docker compose --profile obligations up -d --force-recreate waste-obligations-notifications-net waste-obligations-notifications`.
- **Admin endpoints** (command dead-letter queue status, inspect, redrive) use Basic sign-in as `Developer` /
  `developer-pwd`, e.g. `curl -u Developer:developer-pwd http://localhost:8016/admin/notification-commands/dlq/status`.

Override the image tag with `WASTE_OBLIGATIONS_NOTIFICATIONS` (default `latest`).

##### Seeing the events

| What | Where |
| --- | --- |
| Events waste-obligations published | Mongo `waste-obligations`, collection `AuditEvent` (`eventType`, `entityId`, `dispatches.analytics.status`) |
| What the notifications service did | Its log, in Dozzle at http://localhost:8080 or `docker logs -f epr-local-environment-waste-obligations-notifications-1` ("Consumed analytics event …", "Notification command outcome …"). Event and entity IDs are logged as opaque hashes (`opaque-…`); match by time, and use `AuditEvent` for the real IDs |
| Each email command's result | Mongo `waste-obligations-notifications`, collection `NotificationDeliveryRecord` (`notificationType`, `outcome`) |
| Failed or stuck messages | The `…-deadletter` and `…_dlq.fifo` queues in Floci (`aws --endpoint-url http://localhost:4566 sqs get-queue-attributes …` with the dummy `test` credentials), and the admin status endpoint above |

Mongo is at `mongodb://localhost:27017/?directConnection=true` (for example in MongoDB Compass).

#### Browser load testing

To run the browser load tests against locally built versions of the frontend
and Azure stub, use the opt-in override instead of changing the default
obligations profile configuration:

```sh
docker compose -f compose.yml -f compose/waste-obligations-load-test.yml \
  --profile obligations up -d --build
```

The override routes the frontend Account and Waste Organisations calls, and
the Waste Obligations PRN and Waste Organisations calls, to `epr-azure-stub`.
It also enables forwarding of `X-EPR-Load-Test-Session` in the frontend. The
runner itself should be run from the host with `EPR_BASE_URL=https://localhost:8010`,
`EPR_BACKEND_BASE_URL=http://localhost:8007`, and
`EPR_AZURE_STUB_BASE_URL=http://localhost:8011`; this preserves the registered
local Azure AD B2C callback URL.

The packaging front end will be started alongside all necessary services that allow the obligation calculation process to function.

The profile also starts MongoDB as a single-node replica set and Floci with the Waste Obligations analytics SNS topic and the SQS queues subscribed to it (for waste-obligations and [waste-obligations-notifications](#waste-obligations-notifications)) provisioned automatically.

It also starts a shared PostgreSQL instance (`postgres`, published on port 5432). Each service gets its own database, created by the one-shot `postgres-init` service from `compose/init-postgres.sh`. To give a new service a database, add a `create_database <name>` line to that script and make the service depend on `postgres-init` with `condition: service_completed_successfully`. The script skips databases that already exist, so it also works on an existing volume.

A local SQL Server-compatible representation of Synapse is created in `sqledge` before Common
Data API starts. The restore service shallow-fetches the current `main` branch of
`epr-data-sqldb`, converts Synapse physical-storage declarations for SQL Server, restores the
upstream objects required by the Common Data API, and then applies the local baseline seed. The
resolved upstream commit, schema set and map fingerprint are recorded in the database; repeat starts
skip an unchanged source and map. The default `common-data-api` schema set is a static dependency
closure of the current local API surface; set `EPR_LOCAL_SYNAPSE_SCHEMA_SET=full` only when the full
upstream schema is required. See the [restore README](./compose/synapse-sqlserver-restore/README.md)
and [Common Data API testing strategy](./agents/common-data-api-testing-strategy.md).

Once those required SQL elements exist, the restore applies local SQL Server-only access projections
and, by default, optional nonclustered indexes for future-state analytical queries that use them. They
are a local performance optimisation, not a Synapse schema change. Set
`EPR_LOCAL_APPLY_SYNAPSE_LOCAL_OPTIMISATION_INDEXES=false` in `.env` to skip creating the physical
indexes; see the restore README for behaviour when indexes already exist.

The restore defaults to enabled. Set `EPR_LOCAL_RESTORE_SYNAPSE_DATABASE=false` in `.env` to use an
already-created local database without fetching or restoring it. The shallow source checkout is
retained under `.cache/synapse-source` in this repository and ignored by Git; see the restore README
for its lifecycle.

This approach should provide an early feedback loop yet there could still be subtle syntax/behaviour differences between a Synapse and SQL server instance.

### regulator

Add the [mock B2C](#mock-b2c) overlay to sign in without the Azure VPN or any regulator B2C secrets:

```
docker compose -f compose.yml -f compose.b2cmock.yml --profile regulator up -d --build
```

#### Regulator frontends

As in CDP, both regulator frontends are served from one origin by [regulators-waste-proxy](https://github.com/DEFRA/regulators-waste-proxy), at https://localhost:3000:

| Path | Frontend |
| --- | --- |
| https://localhost:3000/dashboard | `waste-regulator-dashboard-fe` (also where https://localhost:3000/ redirects) |
| https://localhost:3000/certificates-of-compliance | `waste-packaging-regulators-fe` |

The proxy removes the path prefix before forwarding and sends it in `X-Forwarded-Prefix`, which each frontend uses to build its links, cookie paths and B2C redirect URI. The proxy terminates TLS. The frontends themselves are only reachable inside the Docker network, over HTTP.

#### Seeded regulator users

Seeded in [the accounts database](compose/epr-backend-account-microservice-migrations/seed.sql) against the four regulator organisations, and listed in [`users.json`](mocks/B2CMock/users.json) for the mock's picker:

| Nation | Role | Name | `userId` (for `B2CMOCK_AUTO_SELECT_USER_ID`) |
| --- | --- | --- | --- |
| England | Regulator Admin | James Walker | `eb8d75a1-eca8-4433-aeb4-95b5d6df3afa` |
| England | Regulator Basic | Priya Shah | `3d3e1599-a6a6-4737-a77e-c34bc03c9efc` |
| Wales | Regulator Admin | Elin Evans | `48c89416-befd-44bd-82c2-7207998fca9f` |
| Scotland | Regulator Admin | Fiona MacLeod | `411b803f-8b76-4157-9f3c-929600b0c470` |
| Northern Ireland | Regulator Admin | Patrick O'Neill | `5d8d8dac-3d95-43d1-9db7-0b87615c6061` |

#### Case Management

The regulator profile runs [waste-regulator-case-management](https://github.com/DEFRA/waste-regulator-case-management) at http://localhost:8020 (`/health`, `/openapi/v1.json`), with its own database in the shared MongoDB and its analytics topic in Floci. `waste-packaging-regulators-fe` calls it with case management turned on (`CASE_MANAGEMENT_ENABLED`), so the case list is at https://localhost:3000/certificates-of-compliance/cases.

- **API keys.** Both callers' API keys are set, so the frontend and the seed must send their key in `x-cdp-auth-key` on every request, as in CDP. Without them Development trusts bare headers, which would hide a key mismatch. The local values are in `compose.yml`.
- **Seeded cases (temporary).** Until [waste-case-intake-processor](https://github.com/DEFRA/waste-case-intake-processor) consumes waste-obligations' events, the one-shot `waste-regulator-case-management-seed` service ([`seed.mjs`](compose/waste-regulator-case-management-seed/seed.mjs)) stands in for it. It creates a CSoC case for every compliance declaration in waste-obligations: same id, organisation, producer type and nation, and the declaration's current state. Cases are keyed on the declaration id, so running it again creates nothing new. To add cases, add compliance declarations to [`waste-obligations-seed`](compose/waste-obligations-seed/payloads/compliance-declarations). Once the processor is running here, it replaces this seed and the same declarations arrive through the real event path.
- **Completion events.** Accepting or cancelling a case publishes a `csoc.case.concluded` event to the `waste_regulator_case_management_completion_events` topic in Floci. Nothing here subscribes to it yet, so the compliance declaration in waste-obligations keeps its seeded state.

#### CSoC import (waste-case-intake-processor)

The regulator profile runs [waste-case-intake-processor](https://github.com/DEFRA/waste-case-intake-processor) at http://localhost:8022 (`/health`), with its own database in the shared MongoDB, so the CSoC import can be run locally: it reads every compliance declaration from waste-obligations, stages the case each one becomes, checks the result against waste-obligations' own totals, and can delete what it staged. Its live intake (waste-obligations' events) is off, so `waste-regulator-case-management-seed` still creates the cases.

Set `CIP_ADMIN_SECRET` to the `Acl__Clients__LocalAdmin__Secret` value in `compose.yml`, then:

```
curl -u "LocalAdmin:$CIP_ADMIN_SECRET" -X POST http://localhost:8022/admin/import/extract      # 202 with a runId
curl -u "LocalAdmin:$CIP_ADMIN_SECRET" http://localhost:8022/admin/import/runs/<runId>         # status, counts and the check
curl -u "LocalAdmin:$CIP_ADMIN_SECRET" -X DELETE http://localhost:8022/admin/import/staging    # deletes the staged cases
```

- **The check.** After a complete read, the run's `check` compares waste-obligations' totals with what the run read and staged, per status, registration type, country, obligation year and state (`allMatch`, the rows, the staged cases by state and nation, and the ids of cases that can't be created). Nothing is sent to Case Management.
- **HTTPS to waste-obligations and Case Management.** The processor sends its credentials only over TLS, so waste-obligations also serves https://waste-obligations:8081 and Case Management https://waste-regulator-case-management:8086 with the stack's certificate (their plain-HTTP ports stay for everyone else), and the processor trusts the local root CA through [`init-container.sh`](compose/certs/init-container.sh). The import itself only reads from waste-obligations; Case Management is there for creating the cases later. The processor's admin client is `LocalAdmin` because that script's `sh` drops environment variable names that contain `-`.
- **After pulling this change**, restart the whole stack: the service certificate was regenerated to add `waste-obligations` and `waste-regulator-case-management`, and containers on different certificate generations fail each other's HTTPS calls (see [Certs management](compose/certs/README.md)).

### Submit registration packaging API

The obligations, packaging, regulator and submit-data profiles start `waste-submit-reg-packaging-api` at http://localhost:8019.
It reads approved submissions through `epr-common-data-api` from the local Synapse replica.
The endpoint and `dbo.sp_GetApprovedSubmissionsMycWithObligations` are currently in
[common data API PR 390](https://github.com/DEFRA/epr-common-data-api/pull/390) and
[database PR 557](https://github.com/DEFRA/epr-data-sqldb/pull/557). Until those changes
are published, check out the respective branches in the sibling repositories and use
`eprlocalenv obligations up epr-common-data-api waste-submit-reg-packaging-api epr-data-sqldb`.
The normal images and default schema map do not yet contain the endpoint and procedure.

```sh
curl -u Developer:developer-pwd http://localhost:8019/packaging/2025/producer-material-totals-by-submitter
```

The credentials and database are local; the replica uses seeded data, not live Synapse.

#### Its database schema

The API's Postgres tables come from its Liquibase changelog, which its image doesn't contain: CDP publishes the
changelog separately and applies it from the Portal. Here, before the API starts:

1. `waste-submit-reg-packaging-api-changelog-sync` fetches the API repo's `changelog/` into
   `.cache/waste-submit-reg-packaging-api`, at `main` by default to match the `latest` image. Set
   `WASTE_SUBMIT_REG_PACKAGING_API_CHANGELOG_REF` to a branch or tag to change that.
2. `waste-submit-reg-packaging-api-liquibase` applies it to the `waste_submit_reg_packaging_api` database. Changesets
   already applied are skipped, so it runs on every start.

With `compose/source-build/waste-submit-reg-packaging-api.yml`, it applies the changelog in
`../waste-submit-reg-packaging-api` instead, so a branch's new changesets are applied with its code. A branch from
before the API had a database has no changelog, and nothing is applied (Docker leaves an empty `changelog` folder in
that checkout).

Without this, the API's database has no tables, and its submission period and packaging routes answer 500
(`relation "period_packaging_submission_period" does not exist`).

To apply it by hand, for example after pulling a newer image:

```sh
docker compose --profile submit-data up waste-submit-reg-packaging-api-liquibase
```

### Synthetic obligations data

The optional `data-generator` CLI creates a connected synthetic POM year, matching PRNs and
recalculated obligation records against an already-running obligations stack. It is separate from
the profile Compose file and supports deterministic, manifest-backed runs, scaling, account linking
and explicit local-year replacement. Start with the [data generator README](./tools/data-generator/README.md);
the [decision record](./tools/data-generator/docs/first-iteration.md) explains its scope and
known limits.

### Future-state obligations prototype

`compose.future.yml` adds three local minimal APIs for exploring a future obligations flow against
the same restored Common Data and PRN databases. The `future` profile includes the Common Data
restore and PRN migration dependencies it needs, so it can be started independently:

```sh
docker compose -f compose.yml -f compose.future.yml \
  --profile future up -d --build --wait
```

To run the prototype alongside the existing obligations journey, add `--profile obligations` to
the same command. That profile is not required for the future APIs or their benchmark workflow.

- `record-waste-packaging` — `http://localhost:8016`, replicates the Common Data API call that
  retrieves recycling data for obligation calculation. It currently includes number of days
  obligated; that will eventually be supplied by `waste-packaging-registration`.
- `rrepw` — `http://localhost:8017`, represents the multiple services that comprise RREPW. It
  currently provides PRNs for an organisation.
- `waste-packaging-obligations` — `http://localhost:8018`, represents the new
  `waste-obligations` service currently being built in CDP. It will soon own obligation
  calculations; the prototype currently exposes transient calculation and PRN-assessment
  endpoints. Its [service README](./future/waste-packaging-obligations/README.md) includes endpoint
  details and future-state latency benchmarks.

After generating a year of synthetic data, each service exposes local discovery endpoints so callers
can find the newly generated IDs rather than relying on fixed examples. The complete workflow—from
generation through ID discovery, endpoint calls and baseline-versus-local-SQL benchmarking—is in the
[data generator README](./tools/data-generator/README.md#generate-discover-and-assess-future-state-data).
The [future-state real-time benchmark guide](./future/benchmark/README.md) runs the two obligations
routes and their future-service dependencies across representative compliance-scheme and
direct-registrant volumes.

See [packaging](#packaging) profile for local running.

The cron for the obligation calculator function is set for a single run at 10am. If you need to run the function manually to kick of the process, it can be initiated via:

```
curl -v POST "http://localhost:7234/admin/functions/StoreApprovedSubmissionsFunction" \
-H "x-functions-key: this-is-a-dummy-value" \
-H "Content-Type: application/json" \
-d '{}'
```

You will need to be on the Azure VPN when running this profile.

To stop:

```
docker compose --profile obligations down
```

To remove all, append `-v --remove-orphans`

### submit-data

The Submit Data service: waste-submit-reg-packaging-fe and waste-submit-reg-packaging-api, with the API's MongoDB and
Postgres (database `waste_submit_reg_packaging_api`, created by `postgres-init`), and the `epr-common-data-api` it reads
packaging data from, with its local Synapse replica (`sqledge`, restored by `synapse-sqlserver-restore` from
[epr-data-sqldb](https://github.com/DEFRA/epr-data-sqldb)). `epr-common-data-api` comes from the Azure container
registry, so log in first (see the top of this README).

```
docker compose --profile submit-data up -d --wait
```

Every page of the frontend needs sign-in, except `/health`. compose.yml gives it no B2C settings, so to sign in add
[`compose.b2cmock.yml`](#mock-b2c). Opening a page then sends you to the mock at `https://localhost:8443` to pick a
seeded user:

```
docker compose -f compose.yml -f compose.b2cmock.yml --profile submit-data up -d --build --wait
```

To try a branch of the frontend, add `-f compose/source-build/waste-submit-reg-packaging-fe.yml`, which builds it from
`../waste-submit-reg-packaging-fe` (see [Build services from local source](#build-services-from-local-source)).

#### Who to sign in as

The frontend acts for the signed-in user's organisation. It takes the 6-digit reference number from the token's `orgIds`
claim and looks the organisation up in [waste-submit-stubs](https://github.com/DEFRA/waste-submit-stubs#waste-organisations)
(`waste-submit-stubs`), until the real waste-organisations can be asked by reference number. The stub knows three of
the seeded organisations. Pick a user of one of these:

| Reference number | Organisation | |
| --- | --- | --- |
| `165282` | POP QUEST LTD | A direct producer, not in a scheme |
| `110000` | Northbridge Compliance Solutions Ltd | A compliance scheme operator |
| `110002` | SILVERDALE FOODS LTD | A member of Northbridge's scheme |

Any other user, regulators included, gets the "Forbidden" error page on the report packaging data pages. To add an
organisation, see the stub's README, and build your copy with `-f compose/source-build/waste-submit-stubs.yml`.

| Service | Local URL |
| --- | --- |
| waste-submit-reg-packaging-fe | http://localhost:8020 (through `waste-submit-reg-packaging-fe-proxy`) |
| waste-submit-reg-packaging-api | http://localhost:8019 (Swagger at http://localhost:8019/swagger) |
| cdp-uploader | http://localhost:7337 (`/status/{uploadId}` to see an upload) |
| waste-submit-stubs | http://localhost:8023 (for example `/waste-organisations/organisations/165282`) |

#### Uploading a packaging file

The profile runs the [CDP uploader](https://github.com/DEFRA/cdp-uploader) (`cdp-uploader`), with the buckets, queues
and session table it needs in Floci (made by `cdp-uploader-init`, from `compose/cdp-uploader/init-floci.sh`). It is
wired up as in CDP:

1. Showing the upload page, the frontend asks the API to start an upload, then asks the uploader where to post the
   file (`http://cdp-uploader:7337/initiate`).
2. The browser posts the file to `/upload-and-scan/{uploadId}` on the frontend's own address. In CDP the platform routes
   that to the uploader; here `waste-submit-reg-packaging-fe-proxy` (nginx, on 8020) does, and sends everything else
   to the frontend. The frontend's content security policy only lets a form post to its own address.
3. The uploader's mock scanner takes three seconds and rejects any file with "virus" in its name, in any case. A clean
   file goes into the `waste-submit-packaging-files` bucket, and the uploader reports the result to the API's callback
   (`http://waste-submit-reg-packaging-api:8085/packaging/file-uploads/...`).

To see what arrived:

```
docker compose --profile submit-data run --rm --no-deps --entrypoint aws cdp-uploader-init s3 ls s3://waste-submit-packaging-files --recursive
```

Override the uploader's image with `CDP_UPLOADER` (default `latest`).

The API is the same service the obligations, packaging and regulator profiles start (see
[Submit registration packaging API](#submit-registration-packaging-api)), so it keeps the same port.

The frontend's home page lists the API under **Backend services**. **Healthy** means the frontend called the API's
authenticated `/describe` and the API accepted its key.

The API takes an API key as HTTP Basic credentials. Three local-only clients are set up, all with the `read` scope. The
frontend has `write` too, to start a packaging file upload, and so does `Developer`, for example to delete test
submissions:

| Client | Secret | Used by |
| --- | --- | --- |
| `WasteSubmitRegPackagingFrontend` | `waste-submit-reg-packaging-frontend-pwd` | The frontend, under the client id it uses in CDP |
| `waste-obligations` | `waste-obligations-pwd` | waste-obligations-api (obligations, packaging and regulator profiles) |
| `Developer` | `developer-pwd` | You: curl, Postman, Swagger |

```
curl -u Developer:developer-pwd http://localhost:8019/packaging/2024/producer-material-totals-by-submitter
```

#### Deleting test submissions

To start again with a test organisation, delete its packaging submissions by its 6-digit reference number:

```
curl -u Developer:developer-pwd -X DELETE http://localhost:8019/admin/packaging/submissions/165282
```

It answers with how many it deleted, or 404 `packaging.organisation_not_found` if
[waste-submit-stubs](https://github.com/DEFRA/waste-submit-stubs) doesn't have the organisation. Uploaded files stay in
the bucket. Only the submit-data profile starts the stub, so in the other profiles the delete fails.

#### Where the packaging data comes from

The API reads approved submissions from epr-common-data-api's `GET /api/submissions/v1/pom/approved-submissions/{year}`
(SUB-410), which runs `dbo.sp_GetApprovedSubmissionsMycWithObligations` against the local Synapse replica. It returns
only what is seeded there, so seed approved submissions for the year first: see
[Synthetic obligations data](#synthetic-obligations-data) and
[agents/common-data-api-testing-strategy.md](agents/common-data-api-testing-strategy.md). Until the endpoint and
procedure are published, run the branches as described in
[Submit registration packaging API](#submit-registration-packaging-api).

Override the images with `WASTE_SUBMIT_REG_PACKAGING_FE`, `WASTE_SUBMIT_REG_PACKAGING_API` and `WASTE_SUBMIT_STUBS`
(default `latest`, from Docker Hub), as in [Override image tag](#override-image-tag).

```
docker compose --profile submit-data down
```

## Seeded users (packaging profile)

The following users are seeded into the account microservice DB via `compose/epr-backend-account-microservice-migrations/seed.sql`.

Service roles: `1 = Approved Person`, `2 = Delegated Person`, `3 = Basic User`.

### Compliance Scheme — "Organisation Name" (CHN `12345678`)

| Email | Role | UserId |
|-------|------|--------|
| `test+17122025143216@ee.com` | Approved Person | `579C319D-D552-47A2-BF4C-5A125A3183BC` |
| `test.account2+07042026@example.com` | Delegated Person (nominated by `test+17122025143216@ee.com`) | `ef2fd2a5-24bf-4b22-89a0-17a0367aee1c` |
| `test.account2+260407@example.com` | Basic User | `13e26b8a-e2b2-4870-b040-d6bdf5d689fa` |

### Direct Producer — "POP QUEST LTD" (CHN `17121895`)

| Email | Role | UserId |
|-------|------|--------|
| `test+directproducer@ee.com` | Approved Person | `79d0deab-c22d-4c30-8082-508ff8dc1bd7` |
| `bmmmdmgz@sharklasers.com` | Delegated Person (nominated by `test+directproducer@ee.com`) | `513a78ee-d5bf-4fa4-9d8f-136550ea6072` |
| `test.account2+31032026@example.com` | Basic User | `d062d4fe-34f8-468e-ada8-d950cc9a3c2a` |

#### Subsidiaries (2)

Linked via `OrganisationRelationships` (type `Parent`) + `SubsidiaryOrganisations`, same as the
Northbridge subsidiaries below. No login accounts of their own.

| Subsidiary | CHN | Parent |
|---|---|---|
| POP QUEST (NORTH) LTD | `17121896` | POP QUEST LTD |
| POP QUEST (SOUTH) LTD | `17121897` | POP QUEST LTD |

Identifiers — the same organisation reference number is used in every store, so the id shown in the UI
is the id you will find in the data and in the uploaded files:

| Organisation | CHN | Reference number | `ExternalId` |
|---|---|---|---|
| POP QUEST LTD | `17121895` | `165282` | `e2316c5e-d434-41da-8274-494dc0762d20` |
| POP QUEST (NORTH) LTD | `17121896` | `165283` | `3f7c1a94-2d18-4e6b-9c05-7a1e4b8d3c62` |
| POP QUEST (SOUTH) LTD | `17121897` | `165284` | `b5e90d27-6c3a-4f81-a24e-8d0f5b7c91a3` |

That one number is `Organisations.ReferenceNumber` in the account microservice DB (what the UI shows
on the organisation and subsidiaries pages, and what `SubsidiaryOrganisations.SubsidiaryId` holds),
`rpd.Organisations.ReferenceNumber` in the Synapse replica, the `organisation_id`/`subsidiary_id`
columns in `rpd.Pom`/`rpd.CompanyDetails` and in the CSVs under `compose/seed-data/popquest/`, and
`OrganisationId`/`SubsidiaryId` in the PayCal registration tables.

These must agree: the real `sp_DP_Pom_Resubmitted_ByDPID` finds a direct producer with
`rpd.Organisations.ReferenceNumber = @DPOrganisation_ID`, where that parameter is the reference number
the calling service knows from the account DB. The seed therefore sets `ReferenceNumber` explicitly
rather than letting the `OrganisationReferenceNumber` sequence assign it — a sequence value depends on
how many organisations were inserted first, so it drifts whenever the seed is reordered or re-run.

The Northbridge family below follows the same rule — its reference numbers are pinned to
`110000` (the scheme), `110001`-`110010` (the 10 members) and `110011`-`110014` (the 4
subsidiaries), matching Synapse, the CSVs and PayCal.

#### Seeded submissions

This organisation is the Direct Producer counterpart to the Northbridge compliance-scheme data
below — same journeys, but exercising the direct-producer code paths (producer fee endpoint rather
than compliance-scheme, nation resolved from the account service, no `ComplianceSchemeId` anywhere).
The producer and both subsidiaries appear in the POM and company-details data.

| Journey | Period | State |
|---|---|---|
| Registration | January to December 2025 | Approved |
| Registration | January to December 2026 | Approved |
| Packaging data (POM) | January to June 2025 | Approved |
| Packaging data (POM) | July to December 2025 | Approved, then **a resubmission in progress** — fee ready to view, not paid or finally submitted |
| Packaging data (POM) | January to June 2026 | Approved, then a corrected file **rejected** by the regulator |

The 2025 H2 resubmission fee uses the upstream
`sp_PomResubmissionPaycalParameters` procedure restored from `epr-data-sqldb` (reference
`PQL-2025H2-POM-RESUB-0001`, member count 3 = the producer plus its 2 subsidiaries).

This data spans four places that must be kept in step, all keyed on the same SubmissionId/FileId/
BlobName GUIDs: the CSVs in `compose/seed-data/popquest/` (uploaded to Azurite by `azurite-init`),
`compose/synapse-sqlserver-restore/seed/baseline.sql`, `mocks/CosmosDbInit/Program.cs`, and
`compose/epr-payment-service-migrations/seed.sql`.

### Direct Producer — "SMALLWOOD TRADING LTD" (CHN `19234567`)

The Small-producer counterpart to POP QUEST LTD above, which is Large-only — added so
`epr-playwright-bdd`'s devlocal registration tests can exercise a Direct Producer + Small
combination. No delegated or basic user, no subsidiaries.

| Email | Role | UserId |
|-------|------|--------|
| `test.account1+dev9+1791181930470+16070-AUTO_TEST_DONT_USE@example.com` | Approved Person | `DDA43611-5AA2-44BF-B449-B4734DD32694` |

The email ends `-AUTO_TEST_DONT_USE@example.com` and the `UserId` is the real Azure B2C Object
ID (`oid`) for that account in the shared tenant — the same requirement as the Northbridge accounts
below. A fictional UserId will let the seed insert run but will not authenticate; this bit the first
version of this seed (see git history on this file around when Smallwood was added).

Identifiers — same cross-store agreement rule as POP QUEST LTD above:

| Organisation | CHN | Reference number | `ExternalId` |
|---|---|---|---|
| SMALLWOOD TRADING LTD | `19234567` | `165290` | `64fa50de-2f7d-49e8-8cb2-c4106386b023` |

`165290` is `Organisations.ReferenceNumber` in the account microservice DB,
`rpd.Organisations.ReferenceNumber` in the Synapse replica, the `organisation_id` column in
`rpd.CompanyDetails` and in `compose/seed-data/smallwood/Smallwood_CompanyDetails_2026.csv`, and
`OrganisationId` in the PayCal registration tables.

#### Seeded submissions

One already-granted registration only — no 2025 (`Lookup.SubmissionPeriod` only splits registration
windows by producer size from 2026 onward; the 2025 window isn't split by size, so it can't carry a
Small-specific registration) and no packaging data (POM) — `dpPackagingDataDevLocal.feature` only
exercises POP QUEST LTD today.

| Journey | Period | State |
|---|---|---|
| Registration | January to December 2026 | Approved |

Application reference `PEPR16529026P1S` (fee paid `£1,850.00`), registration reference
`SWD-2026-REG-0001`, regulator nation `GB-ENG`. Spans the same four places POP QUEST LTD's data
does, all keyed on the same SubmissionId/FileId/BlobName GUIDs: the CSV in
`compose/seed-data/smallwood/` (uploaded to Azurite by `azurite-init`),
`compose/synapse-sqlserver-restore/seed/baseline.sql`, `mocks/CosmosDbInit/Program.cs`, and
`compose/epr-payment-service-migrations/seed.sql`.

### Compliance Scheme — "Northbridge Compliance Solutions Ltd" (CHN `11000000`)

| Email | Role | UserId |
|-------|------|--------|
| `test.account1+dev9+1784615966009+09640-DONT_USE@example.com` | Approved Person | `94BFD894-8F64-4F8D-9975-259D08786C2B` |
| `test.account1+dev9+1784616197060+61532-DONT_USE@example.com` | Delegated Person (nominated by the Approved Person above) | `F0CA633F-C62F-4DDB-8009-893C1DF9EBC3` |
| `test.account1+dev9+1784616229626+56548-DONT_USE@example.com` | Basic User | `637B0DEA-83FA-49CE-AFD9-C5527A820CE1` |

The scheme organisation itself has reference number `110000`; its members are `110001`-`110010`
and their subsidiaries `110011`-`110014` (see the note under POP QUEST LTD above for why these
are pinned in the seed rather than sequence-assigned).

Viewing the scheme members panel on this account's landing page requires the `FeatureManagement__ShowComplianceSchemeMemberManagement` env var set to `true` on the `epr-packaging-frontend` service in `compose.yml` (defaults to `false` in the shipped image).

#### Members of Northbridge Compliance Solutions Ltd (10)

Each row is its own direct producer organisation, linked to the scheme via `OrganisationsConnections` + `SelectedSchemes`, with a single Approved Person account.

| Organisation | CHN | Reference number | Email | UserId |
|---|---|---|---|---|
| BRAMBLEWOOD PACKAGING LTD | `11000001` | `110001` | `test.account1+dev9+1782714701839+98807-DONT_USE@example.com` | `A16AE06C-3629-4F04-89A6-B8D1912C99FE` |
| SILVERDALE FOODS LTD | `11000002` | `110002` | `test.account1+dev9+1782714726947+48306-DONT_USE@example.com` | `972111C5-42D1-4AAA-A076-BD61098A75C7` |
| TIDELINE BEVERAGES LTD | `11000003` | `110003` | `test.account1+dev9+1782714740443+61628-DONT_USE@example.com` | `8CE8A6C7-16E6-412F-ABBE-036C2DD7E11A` |
| COPPERGATE HOMEWARES LTD | `11000004` | `110004` | `test.account1+dev9+1782714811219+93870-DONT_USE@example.com` | `410953E4-5D24-4A3C-95F6-E38E8E6802A1` |
| FERNLEIGH COSMETICS LTD | `11000005` | `110005` | `test.account1+dev9+1782714821734+90170-DONT_USE@example.com` | `575067A3-F25E-4B5A-91BC-5BC763BF7556` |
| QUARRYSTONE HARDWARE LTD | `11000006` | `110006` | `test.account1+dev9+1782714833475+55076-DONT_USE@example.com` | `9ECC9140-47E7-4E5E-9B71-1FF3129C5EB5` |
| MAPLECROFT STATIONERY LTD | `11000007` | `110007` | `test.account1+dev9+1782714878221+10813-DONT_USE@example.com` | `103B8411-58F4-4B71-B985-B3A4450B32B3` |
| HARBOURVIEW TEXTILES LTD | `11000008` | `110008` | `test.account1+dev9+1782714888354+70374-DONT_USE@example.com` | `FFD8A042-7BFB-4CE6-BC3A-3BD2E6CDEFE9` |
| GREENFIELD DAIRY LTD | `11000009` | `110009` | `test.account1+dev9+1782714921449+05316-DONT_USE@example.com` | `296C40CC-6694-4E42-95C3-DFD1C0F9692C` |
| STONEBRIDGE ELECTRONICS LTD | `11000010` | `110010` | `test.account1+dev9+1782715019923+87659-DONT_USE@example.com` | `F3F0C069-B981-44CE-946C-484B943B763A` |

#### Subsidiaries (4)

Linked via `OrganisationRelationships` (type `Parent`) + `SubsidiaryOrganisations`. Subsidiaries have no login account of their own — they're managed under their parent member's account.

| Subsidiary | CHN | Reference number | Parent member |
|---|---|---|---|
| BRAMBLEWOOD PACKAGING (NORTH) LTD | `11000011` | `110011` | BRAMBLEWOOD PACKAGING LTD |
| BRAMBLEWOOD PACKAGING (SOUTH) LTD | `11000012` | `110012` | BRAMBLEWOOD PACKAGING LTD |
| SILVERDALE FOODS DISTRIBUTION LTD | `11000013` | `110013` | SILVERDALE FOODS LTD |
| SILVERDALE FOODS RETAIL LTD | `11000014` | `110014` | SILVERDALE FOODS LTD |

All emails above end `-DONT_USE@example.com` and their `UserId` values are the real Azure B2C Object IDs (`oid`) for those accounts in the shared tenant — see the note earlier in this README that the B2C user's `oid`/`sub` must match a seeded account `UserId` for why this matters.

All enrolments are seeded with `EnrolmentStatusId = 3` (Approved/Active).

## Govuk Notify emails

The `waste-obligations` service uses Govuk Notify. The service is configured with an env var in the .env.example file that needs to be
set. See guidance in the .env.example file.

Default configuration is to use Wiremock but you can comment out the base address line in the compose.yml file and use the real service, alongside using a valid API key (ideally a test key that will allow you to observe what emails have been sent in the Govuk Notify portal).

## Contributing

### Adding services

If the new service serves HTTPS on the docker network under its compose service name (i.e. anything else in the stack calls it as `https://<service-name>:...`), the self-signed cert needs that name added as a SAN or .NET clients will fail with `RemoteCertificateNameMismatch`. See [compose/certs/README.md](compose/certs/README.md) for the regen steps.

## Licence Information

THIS INFORMATION IS LICENSED UNDER THE CONDITIONS OF THE OPEN GOVERNMENT LICENCE found at:

http://www.nationalarchives.gov.uk/doc/open-government-licence/version/3

### About the licence

The Open Government Licence (OGL) was developed by the Controller of Her Majesty's Stationery Office (HMSO) to enable information providers in the public sector to license the use and re-use of their information under a common open licence.

It is designed to encourage use and re-use of information freely and flexibly, with only a few conditions.
