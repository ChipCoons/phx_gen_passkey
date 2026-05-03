defmodule Mix.Tasks.Passkeys.Install do
  use Mix.Task

  alias PhxGenPasskey.Injector

  @shortdoc "Adds WebAuthn passkey auth to a phx.gen.auth project"

  @moduledoc """
  Generates passkey (WebAuthn) authentication files and wires them into an
  existing `phx.gen.auth` project.

  ## Usage

      mix passkeys.install Accounts User users

  ## Options

      --rp-name     Relying party name shown in the browser prompt (default: app name)
      --rp-id       Relying party ID / domain (default: "localhost")
      --no-login-live       Skip generating PasskeyLogin LiveView
      --no-management-live  Skip generating PasskeyManagementLive LiveView
  """

  # --- Entry point ---

  def run(args) do
    {opts, argv, _} =
      OptionParser.parse(args,
        switches: [
          rp_name: :string,
          rp_id: :string,
          no_management_live: :boolean,
          no_login_live: :boolean
        ]
      )

    [context, user_schema, plural] = parse_args!(argv)

    otp_app = otp_app()
    app_module = app_module()
    web_module = "#{app_module}Web"
    rp_name = opts[:rp_name] || app_name()
    rp_id = opts[:rp_id] || "localhost"
    schema_singular = Macro.underscore(user_schema)
    context_dir = Macro.underscore(context)
    user_pk_type = detect_user_pk_type(otp_app, context_dir, schema_singular)

    assigns = [
      otp_app: otp_app,
      app_module: app_module,
      web_module: web_module,
      context: context,
      user_schema: user_schema,
      plural: plural,
      schema_singular: schema_singular,
      rp_name: rp_name,
      rp_id: rp_id,
      user_pk_type: user_pk_type
    ]

    check_auth_exists!(assigns)
    check_duplicate_run!(assigns)

    copy_new_files(assigns, opts)
    inject_wax_dependency(otp_app)
    inject_context_functions(assigns)
    inject_session_controller_function(assigns)
    inject_routes(assigns, opts)
    unless opts[:no_login_live], do: inject_login_link(assigns)
    unless opts[:no_management_live], do: inject_settings_link(assigns)
    maybe_inject_js_hooks(assigns)

    inject_wax_config()
    print_next_steps(assigns)
  end

  # --- Prerequisite checks ---

  defp check_auth_exists!(assigns) do
    otp_app = assigns[:otp_app]
    context = assigns[:context] |> Macro.underscore()
    schema = assigns[:user_schema] |> Macro.underscore()
    user_path = "lib/#{otp_app}/#{context}/#{schema}.ex"
    plug_path = "lib/#{otp_app}_web/user_auth.ex"

    missing = !File.exists?(user_path) || !File.exists?(plug_path)

    if missing do
      Mix.shell().info("""
      \nPhoenix authentication does not appear to be set up.
      Expected files not found:
        #{user_path}
        #{plug_path}

      Run the following first:

          mix phx.gen.auth #{assigns[:context]} #{assigns[:user_schema]} #{assigns[:plural]}

      Then re-run:

          mix passkeys.install #{assigns[:context]} #{assigns[:user_schema]} #{assigns[:plural]}

      Would you like to run it now?
      """)

      if Mix.shell().yes?("Run mix phx.gen.auth now?") do
        Mix.Task.run("phx.gen.auth", [assigns[:context], assigns[:user_schema], assigns[:plural]])
        Mix.Task.reenable("phx.gen.auth")
      else
        Mix.raise("Aborted. Run `mix phx.gen.auth` first.")
      end
    end
  end

  defp check_duplicate_run!(assigns) do
    otp_app = assigns[:otp_app]
    context = assigns[:context] |> Macro.underscore()
    cred_path = "lib/#{otp_app}/#{context}/passkey_credential.ex"

    if File.exists?(cred_path) do
      Mix.shell().info("\nPasskey credential schema already exists at #{cred_path}.")

      unless Mix.shell().yes?("Overwrite and re-run?") do
        Mix.raise("Aborted.")
      end
    end
  end

  # --- File generation ---

  defp copy_new_files(assigns, opts) do
    otp_app = assigns[:otp_app]
    context = assigns[:context] |> Macro.underscore()

    files = [
      {"passkey_credential.ex.eex",
       "lib/#{otp_app}/#{context}/passkey_credential.ex"},
      {"passkey_controller.ex.eex",
       "lib/#{otp_app}_web/controllers/passkey_controller.ex"},
      {"passkey_hook.js",
       "assets/js/passkey_hook.js"}
    ]

    login_files =
      if opts[:no_login_live],
        do: [],
        else: [
          {"passkey_login_live.ex.eex",
           "lib/#{otp_app}_web/live/user_live/passkey_login.ex"}
        ]

    mgmt_files =
      if opts[:no_management_live],
        do: [],
        else: [
          {"passkey_management_live.ex.eex",
           "lib/#{otp_app}_web/live/user_live/passkey_management_live.ex"}
        ]

    test_files = [
      {"test_integration/passkey_files_test.exs.eex",
       "test/passkey/passkey_files_test.exs"},
      {"test_integration/passkey_schema_test.exs.eex",
       "test/passkey/passkey_schema_test.exs"},
      {"test_integration/passkey_accounts_test.exs.eex",
       "test/passkey/passkey_accounts_test.exs"},
      {"test_integration/passkey_routes_test.exs.eex",
       "test/passkey/passkey_routes_test.exs"},
      {"test_integration/passkey_controller_test.exs.eex",
       "test/passkey/passkey_controller_test.exs"},
      {"test_integration/passkey_hook_test.exs.eex",
       "test/passkey/passkey_hook_test.exs"}
    ]

    migration_path =
      "priv/repo/migrations/#{migration_timestamp()}_create_passkey_credentials.exs"

    for {template, target} <- files ++ login_files ++ mgmt_files ++ test_files do
      content =
        if String.ends_with?(template, ".js"),
          do: File.read!(Path.join(template_dir(), template)),
          else: EEx.eval_file(Path.join(template_dir(), template), assigns)

      Mix.Generator.create_file(target, content)
    end

    Mix.Generator.create_file(
      migration_path,
      EEx.eval_file(Path.join(template_dir(), "passkey_migration.exs.eex"), assigns)
    )
  end

  # --- Injection functions ---

  defp inject_wax_dependency(otp_app) do
    _ = otp_app
    path = "mix.exs"
    content = File.read!(path)
    dep = ~s|{:wax_, "~> 0.7"}|

    case inject_after_pattern(content, "defp deps do\n    [\n", "      #{dep},\n", dep) do
      {:ok, new_content} ->
        File.write!(path, new_content)
        Mix.shell().info([:green, "* injecting ", :reset, "#{dep} into mix.exs"])

      :already_present ->
        Mix.shell().info([:yellow, "* skipping ", :reset, "wax_ already in mix.exs"])

      {:error, :pattern_not_found} ->
        Mix.shell().error(
          "Could not auto-inject wax_ into mix.exs. Add it manually:\n\n    #{dep}"
        )
    end
  end

  defp inject_context_functions(assigns) do
    otp_app = assigns[:otp_app]
    context = assigns[:context] |> Macro.underscore()
    path = "lib/#{otp_app}/#{context}.ex"
    marker = "def create_passkey_registration_challenge"

    content = File.read!(path)
    snippet = EEx.eval_file(Path.join(template_dir(), "context_functions.ex.eex"), assigns)

    case inject_before_final_end(content, snippet, marker) do
      {:ok, new_content} ->
        File.write!(path, new_content)
        Mix.shell().info([:green, "* injecting ", :reset, "passkey functions into #{path}"])

      :already_present ->
        Mix.shell().info([:yellow, "* skipping ", :reset, "passkey functions already in #{path}"])
    end
  end

  defp inject_session_controller_function(assigns) do
    otp_app = assigns[:otp_app]
    path = "lib/#{otp_app}_web/controllers/user_session_controller.ex"
    marker = "def create_from_passcode"

    content = File.read!(path)

    snippet =
      EEx.eval_file(
        Path.join(template_dir(), "session_controller_function.ex.eex"),
        assigns
      )

    case inject_before_final_end(content, snippet, marker) do
      {:ok, new_content} ->
        File.write!(path, new_content)
        Mix.shell().info([:green, "* injecting ", :reset, "create_from_passcode into #{path}"])

      :already_present ->
        Mix.shell().info([:yellow, "* skipping ", :reset, "create_from_passcode already present"])
    end
  end

  defp inject_routes(assigns, opts) do
    otp_app = assigns[:otp_app]
    web_module = assigns[:web_module]
    plural = assigns[:plural]
    schema_singular = assigns[:schema_singular]
    path = "lib/#{otp_app}_web/router.ex"
    content = File.read!(path)

    api_routes = """

  ## Passkey API — registration (requires auth)
  scope "/auth/passkey", #{web_module} do
    pipe_through [:browser, :require_authenticated_user]

    get "/registration-challenge", PasskeyController, :registration_challenge
    post "/register", PasskeyController, :register
  end

  ## Passkey API — authentication (public)
  scope "/auth/passkey", #{web_module} do
    pipe_through [:browser]

    get "/authentication-challenge", PasskeyController, :authentication_challenge
    post "/authenticate", PasskeyController, :authenticate
  end
  """

    login_post =
      ~s(    post "/#{plural}/log-in/passkey", UserSessionController, :create_from_passcode\n)

    login_live_line =
      ~s(      live "/#{plural}/log-in/passkey", UserLive.PasskeyLogin, :new\n)

    mgmt_live_line =
      ~s(      live "/#{plural}/settings/passkeys", UserLive.PasskeyManagementLive, :index\n)

    new_content =
      content
      |> maybe_inject_before_final_end(api_routes, "PasskeyController, :register")
      |> then(fn c ->
        # Inject adjacent to the existing login POST so it stays inside the same scope block.
        anchor = ~s(    post "/#{plural}/log-in", UserSessionController, :create\n)

        case Injector.inject_after_pattern(c, anchor, login_post, "create_from_passcode") do
          {:ok, new_c} ->
            new_c

          :already_present ->
            c

          {:error, :pattern_not_found} ->
            Mix.shell().info([
              :yellow,
              "* could not find post /#{plural}/log-in route — appending passkey POST at router end",
              :reset,
              " (move it manually inside the correct scope)"
            ])

            maybe_inject_before_final_end(c, login_post, "create_from_passcode")
        end
      end)
      |> then(fn c ->
        if opts[:no_login_live],
          do: c,
          else:
            inject_inside_live_session(
              c,
              "current_#{schema_singular}",
              login_live_line,
              "PasskeyLogin"
            )
      end)
      |> then(fn c ->
        if opts[:no_management_live],
          do: c,
          else:
            inject_inside_live_session(
              c,
              "require_authenticated_#{schema_singular}",
              mgmt_live_line,
              "PasskeyManagementLive"
            )
      end)

    if new_content != content do
      File.write!(path, new_content)
      Mix.shell().info([:green, "* injecting ", :reset, "passkey routes into #{path}"])
    else
      Mix.shell().info([
        :yellow,
        "* skipping ",
        :reset,
        "passkey routes already present in #{path}"
      ])
    end
  end

  defp inject_login_link(assigns) do
    otp_app = assigns[:otp_app]
    plural = assigns[:plural]
    schema_singular = assigns[:schema_singular]
    path = "lib/#{otp_app}_web/live/#{schema_singular}_live/login.ex"

    unless File.exists?(path) do
      Mix.shell().info([
        :yellow,
        "* skipping ",
        :reset,
        "#{path} not found — add passkey login link manually"
      ])

      :skip
    else
      content = File.read!(path)

      if String.contains?(content, "log-in/passkey") do
        Mix.shell().info([:yellow, "* skipping ", :reset, "passkey login link already in #{path}"])
      else
        case inject_before_layouts_close(content, plural, "log-in/passkey", "Log in with passkey") do
          {:ok, new_content} ->
            File.write!(path, new_content)
            Mix.shell().info([:green, "* injecting ", :reset, "passkey login link into #{path}"])

          :not_found ->
            Mix.shell().info([
              :yellow,
              "* could not find </Layouts.app> in #{path} ",
              :reset,
              "— add passkey login link manually:\n\n    <.link navigate={~p\"/#{plural}/log-in/passkey\"}>Log in with passkey</.link>"
            ])
        end
      end
    end
  end

  defp inject_settings_link(assigns) do
    otp_app = assigns[:otp_app]
    plural = assigns[:plural]
    schema_singular = assigns[:schema_singular]
    path = "lib/#{otp_app}_web/live/#{schema_singular}_live/settings.ex"

    unless File.exists?(path) do
      Mix.shell().info([
        :yellow,
        "* skipping ",
        :reset,
        "#{path} not found — add passkey management link manually"
      ])

      :skip
    else
      content = File.read!(path)

      if String.contains?(content, "settings/passkeys") do
        Mix.shell().info([
          :yellow,
          "* skipping ",
          :reset,
          "passkey management link already in #{path}"
        ])
      else
        case inject_before_layouts_close(content, plural, "settings/passkeys", "Manage passkeys") do
          {:ok, new_content} ->
            File.write!(path, new_content)
            Mix.shell().info([:green, "* injecting ", :reset, "passkey management link into #{path}"])

          :not_found ->
            Mix.shell().info([
              :yellow,
              "* could not find </Layouts.app> in #{path} ",
              :reset,
              "— add passkey management link manually:\n\n    <.link navigate={~p\"/#{plural}/settings/passkeys\"}>Manage passkeys</.link>"
            ])
        end
      end
    end
  end

  # Injects a <.link> paragraph immediately before </Layouts.app>.
  # Derives indentation from the opening <Layouts.app> tag (which phx.gen.auth generates
  # correctly at 4 spaces) rather than the closing tag (which phx.gen.auth sometimes
  # emits at 0 spaces, causing an outdented heredoc warning). This also corrects the
  # closing tag indentation as a side-effect.
  defp inject_before_layouts_close(content, plural, path_fragment, label) do
    indent =
      case Regex.run(~r/^([ \t]*)<Layouts\.app/m, content, capture: :all_but_first) do
        [i] -> i
        nil -> "    "
      end

    case Regex.run(~r/^[ \t]*<\/Layouts\.app>/m, content) do
      [closing_line] ->
        snippet =
          "#{indent}<p class=\"text-sm text-center mt-4\">\n" <>
            "#{indent}  <.link navigate={~p\"/#{plural}/#{path_fragment}\"} class=\"font-semibold hover:underline\">\n" <>
            "#{indent}    #{label}\n" <>
            "#{indent}  </.link>\n" <>
            "#{indent}</p>\n"

        {:ok, String.replace(content, closing_line, snippet <> "#{indent}</Layouts.app>", global: false)}

      nil ->
        :not_found
    end
  end

  defp maybe_inject_js_hooks(_assigns) do
    path = "assets/js/app.js"

    unless File.exists?(path) do
      Mix.shell().info([
        :yellow,
        "* skipping ",
        :reset,
        "#{path} not found — see manual JS steps below"
      ])

      :skip
    else
      original = File.read!(path)
      import_line = ~s|import {PasskeyRegister, PasskeyAuthenticate} from "./passkey_hook"\n|

      content =
        if String.contains?(original, "passkey_hook") do
          original
        else
          new_c =
            Regex.replace(
              ~r/(import .+ from .+\n)(?!import)/,
              original,
              "\\1#{import_line}",
              global: false
            )

          if new_c != original do
            Mix.shell().info([:green, "* injecting ", :reset, "passkey_hook import into #{path}"])
          end

          new_c
        end

      # Check `original` specifically for a hooks registration, not just the import.
      # The import line also contains "PasskeyRegister" and would cause a false positive.
      hooks_registered? = Regex.match?(~r/hooks:\s*\{\s*PasskeyRegister/, original)

      content =
        if hooks_registered? do
          content
        else
          {new_c, injected} =
            cond do
              String.contains?(content, "hooks: {") ->
                new_c =
                  Regex.replace(
                    ~r/hooks: \{/,
                    content,
                    "hooks: { PasskeyRegister, PasskeyAuthenticate, ",
                    global: false
                  )

                {new_c, true}

              String.contains?(content, "hooks:") ->
                {content, false}

              true ->
                case inject_before_pattern(
                       content,
                       "\n})",
                       "\n  hooks: { PasskeyRegister, PasskeyAuthenticate },",
                       "PasskeyRegister"
                     ) do
                  {:ok, new_c} -> {new_c, true}
                  _ -> {content, false}
                end
            end

          if injected do
            Mix.shell().info([:green, "* injecting ", :reset, "passkey hooks into #{path}"])
          else
            Mix.shell().info("""
            \n[manual step] Register hooks in your LiveSocket constructor in #{path}:

                hooks: { PasskeyRegister, PasskeyAuthenticate, ...other hooks }
            """)
          end

          new_c
        end

      File.write!(path, content)
    end
  end

  # --- Injection helpers (delegated to PhxGenPasskey.Injector) ---

  defp inject_inside_live_session(content, live_session_name, route_line, idempotency_marker),
    do: Injector.inject_inside_live_session(content, live_session_name, route_line, idempotency_marker)

  defp inject_before_final_end(content, snippet, idempotency_marker),
    do: Injector.inject_before_final_end(content, snippet, idempotency_marker)

  defp maybe_inject_before_final_end(content, snippet, idempotency_marker),
    do: Injector.maybe_inject_before_final_end(content, snippet, idempotency_marker)

  defp inject_after_pattern(content, pattern, to_inject, idempotency_marker),
    do: Injector.inject_after_pattern(content, pattern, to_inject, idempotency_marker)

  defp inject_before_pattern(content, pattern, to_inject, idempotency_marker),
    do: Injector.inject_before_pattern(content, pattern, to_inject, idempotency_marker)

  # --- App introspection and output ---

  defp detect_user_pk_type(otp_app, context_dir, schema_singular) do
    path = "lib/#{otp_app}/#{context_dir}/#{schema_singular}.ex"
    content = if File.exists?(path), do: File.read!(path), else: ""

    if String.contains?(content, ":binary_id") or String.contains?(content, "Ecto.UUID"),
      do: :binary_id,
      else: :id
  end

  defp otp_app, do: Mix.Project.config()[:app] |> Atom.to_string()
  defp app_module, do: otp_app() |> Macro.camelize()
  defp app_name, do: Mix.Project.config()[:name] || app_module()

  defp migration_timestamp do
    {{y, mo, d}, {h, mi, s}} = :calendar.universal_time()
    "#{y}#{pad(mo)}#{pad(d)}#{pad(h)}#{pad(mi)}#{pad(s)}"
  end

  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")

  defp template_dir do
    case :code.priv_dir(:phx_gen_passkey) do
      {:error, _} ->
        Path.expand("../../../priv/templates/phx.gen.passkey", __DIR__)

      path ->
        Path.join(to_string(path), "templates/phx.gen.passkey")
    end
  end

  defp parse_args!([context, schema, plural]), do: [context, schema, plural]

  defp parse_args!(_) do
    Mix.raise("""
    Expected three arguments: context schema plural
    Example: mix passkeys.install Accounts User users
    """)
  end

  defp inject_wax_config do
    dev_stanza = """

    # WebAuthn (Wax) — passkey relying-party config
    config :wax_,
      origin: "http://localhost:4000",
      rp_id: :auto
    """

    test_stanza = """

    # WebAuthn (Wax) — passkey relying-party config
    config :wax_,
      origin: "http://localhost:4002",
      rp_id: :auto
    """

    for {path, stanza, label} <- [
          {"config/dev.exs", dev_stanza, "dev"},
          {"config/test.exs", test_stanza, "test"}
        ] do
      if File.exists?(path) do
        content = File.read!(path)

        if String.contains?(content, "config :wax_") do
          Mix.shell().info([:yellow, "* skipping ", :reset, "wax_ config already in #{path}"])
        else
          File.write!(path, content <> stanza)
          Mix.shell().info([:green, "* injecting ", :reset, "wax_ config into #{path}"])
        end
      else
        Mix.shell().info([
          :yellow,
          "* skipping ",
          :reset,
          "#{path} not found — add wax_ #{label} config manually (see below)"
        ])
      end
    end

    Mix.shell().info("""

    For production, add to config/runtime.exs:

        config :wax_,
          origin: System.fetch_env!("PASSKEY_ORIGIN"),
          rp_id: System.get_env("PASSKEY_RP_ID") || :auto

    Note: config/dev.exs changes require a server restart to take effect.
    """)
  end

  defp print_next_steps(_assigns) do
    Mix.shell().info("""
    \nPasskey authentication generated. Next steps:

      1. mix deps.get
      2. mix ecto.migrate

    For production, set PASSKEY_ORIGIN and PASSKEY_RP_ID in your environment and
    add the config :wax_ block shown above to config/runtime.exs.
    """)
  end
end
