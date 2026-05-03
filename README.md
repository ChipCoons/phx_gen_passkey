# phx_gen_passkey

A Mix task that adds WebAuthn passkey authentication to an existing [`phx.gen.auth`](https://hexdocs.pm/phoenix/mix_phx_gen_auth.html) project. Run it once after scaffolding auth; it generates all required files and patches your router, context, session controller, LiveViews, JavaScript, and config.

## Prerequisites

- Phoenix 1.8+
- An existing `phx.gen.auth` scaffold (`mix phx.gen.auth` must have already been run)
- Elixir 1.15+

## Installation

Add `phx_gen_passkey` as a dev-only dependency in your app's `mix.exs`. Since the package is only needed to run the generator, it does not need to be present at runtime.

**From Hex** (once published):

```elixir
{:phx_gen_passkey, "~> 0.1", only: [:dev], runtime: false}
```

**From GitHub:**

```elixir
{:phx_gen_passkey, github: "your-org/phx_gen_passkey", only: [:dev], runtime: false}
```

**From a local path:**

```elixir
{:phx_gen_passkey, path: "/path/to/phx_gen_passkey", only: [:dev], runtime: false}
```

Then fetch dependencies:

```
mix deps.get
```

## Usage

```
mix passkeys.install <Context> <Schema> <plural>
```

Match the same arguments you passed to `phx.gen.auth`. For example, if your auth was generated with:

```
mix phx.gen.auth --live Accounts User users
```

Run:

```
mix passkeys.install Accounts User users
```

> **Note:** `phx.gen.auth` defaults to controller-based auth in Phoenix 1.8+. This installer requires the **LiveView variant** (`--live`). If you ran `phx.gen.auth` without `--live`, re-run it with the flag before using this installer.

After the task completes:

```
mix deps.get
mix ecto.migrate
```

### Options

| Flag | Description |
|------|-------------|
| `--no-login-live` | Skip generating the PasskeyLogin LiveView and its login page link |
| `--no-management-live` | Skip generating the PasskeyManagementLive view and its settings link |
| `--rp-name <name>` | Relying party name shown in the browser prompt (default: app name) |
| `--rp-id <domain>` | Relying party ID / domain (default: `"localhost"`) |

## What the installer does

### Files generated

| File | Purpose |
|------|---------|
| `lib/<app>/<context>/passkey_credential.ex` | Ecto schema for stored passkeys |
| `priv/repo/migrations/<ts>_create_passkey_credentials.exs` | Database migration |
| `lib/<app>_web/controllers/passkey_controller.ex` | JSON endpoints for WebAuthn challenge/response |
| `lib/<app>_web/live/<schema>_live/passkey_login.ex` | LiveView for passwordless login |
| `lib/<app>_web/live/<schema>_live/passkey_management_live.ex` | LiveView for registering and deleting passkeys |
| `assets/js/passkey_hook.js` | JS hooks (`PasskeyRegister`, `PasskeyAuthenticate`) |
| `test/passkey/*.exs` | Integration test templates |

### Files patched

| File | Change |
|------|--------|
| `mix.exs` | Adds `{:wax_, "~> 0.7"}` to deps |
| `lib/<app>/<context>.ex` | Injects passkey functions (register, authenticate, list, delete, label) |
| `lib/<app>_web/controllers/<schema>_session_controller.ex` | Injects `create_from_passcode/2` action |
| `lib/<app>_web/router.ex` | Adds passkey routes inside the correct `live_session` blocks and scope |
| `lib/<app>_web/live/<schema>_live/login.ex` | Adds "Log in with passkey" link |
| `lib/<app>_web/live/<schema>_live/settings.ex` | Adds "Manage passkeys" link |
| `assets/js/app.js` | Adds passkey hook import and registers hooks in `LiveSocket` |
| `config/dev.exs` | Adds `config :wax_` with `origin` and `rp_id` |
| `config/test.exs` | Adds `config :wax_` for test origin |

All patches are idempotent — re-running the task skips anything already present.

## Routes added

```
GET  /auth/passkey/registration-challenge    PasskeyController :registration_challenge
POST /auth/passkey/register                  PasskeyController :register
GET  /auth/passkey/authentication-challenge  PasskeyController :authentication_challenge
POST /auth/passkey/authenticate              PasskeyController :authenticate

# Inside live_session :current_<schema>
GET  /<plural>/log-in/passkey                UserLive.PasskeyLogin :new

# Inside live_session :require_authenticated_<schema>
GET  /<plural>/settings/passkeys             UserLive.PasskeyManagementLive :index

# Inside scope "/", <WebModule>
POST /<plural>/log-in/passkey                UserSessionController :create_from_passcode
```

The literal `/log-in/passkey` route is inserted at the top of `live_session :current_<schema>` so it precedes any `/:token` wildcard routes that `phx.gen.auth` may have generated.

## Context functions added

The following functions are injected into your context module (e.g. `Accounts`):

```elixir
create_passkey_registration_challenge(user)
register_passkey(user, attestation_object, client_data_json, challenge, label \\ nil)
create_passkey_authentication_challenge(email \\ nil)
authenticate_with_passkey(raw_id, authenticator_data, sig, client_data_json, challenge)
list_passkeys(user)
delete_passkey(user, passkey_id)
update_passkey_label(user, passkey_id, label)
```

## Production configuration

The installer writes development and test Wax config automatically. For production, add the following to `config/runtime.exs`:

```elixir
config :wax_,
  origin: System.fetch_env!("PASSKEY_ORIGIN"),   # e.g. "https://app.example.com"
  rp_id: System.get_env("PASSKEY_RP_ID") || :auto
```

`PASSKEY_ORIGIN` must match the exact scheme, host, and port of your app. `rp_id` defaults to `:auto` (inferred from origin) which is correct for most single-domain deployments.

> **Note:** changes to `config/dev.exs` require a server restart; `mix phx.server` does not reload application env on file change.

## Dependency

The installer adds [Wax](https://github.com/tanguilp/wax_) (`:wax_`, note the trailing underscore) to your deps. Wax is an Elixir WebAuthn server library that handles challenge creation and credential verification.

```elixir
{:wax_, "~> 0.7"}
```
