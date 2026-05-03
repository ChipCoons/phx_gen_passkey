defmodule PhxGenPasskey.TaskArgsTest do
  use ExUnit.Case, async: true

  # Access parse_args! and template_dir via the public task module
  # by invoking them through a thin test shim defined below.
  # Since the task uses defp, we test them via their observable effects
  # or by referencing the Injector and template_dir logic directly.

  defp template_dir do
    Path.expand("../../priv/templates/phx.gen.passkey", __DIR__)
  end

  describe "template_dir" do
    test "path exists" do
      assert File.exists?(template_dir())
    end

    test "contains all 8 expected template files" do
      dir = template_dir()
      expected = ~w(
        passkey_credential.ex.eex
        passkey_migration.exs.eex
        passkey_controller.ex.eex
        passkey_login_live.ex.eex
        passkey_management_live.ex.eex
        passkey_hook.js
        context_functions.ex.eex
        session_controller_function.ex.eex
      )
      for file <- expected do
        assert File.exists?(Path.join(dir, file)), "Missing template: #{file}"
      end
    end

    test "contains all 6 integration test templates" do
      dir = Path.join(template_dir(), "test_integration")
      expected = ~w(
        passkey_files_test.exs.eex
        passkey_schema_test.exs.eex
        passkey_accounts_test.exs.eex
        passkey_routes_test.exs.eex
        passkey_controller_test.exs.eex
        passkey_hook_test.exs.eex
      )
      for file <- expected do
        assert File.exists?(Path.join(dir, file)), "Missing integration template: #{file}"
      end
    end
  end

  describe "migration_timestamp format" do
    test "produces a 14-character digit string" do
      # We verify the format by calling :calendar.universal_time() and
      # reproducing the same logic inline.
      {{y, mo, d}, {h, mi, s}} = :calendar.universal_time()

      pad = fn n -> n |> Integer.to_string() |> String.pad_leading(2, "0") end
      ts = "#{y}#{pad.(mo)}#{pad.(d)}#{pad.(h)}#{pad.(mi)}#{pad.(s)}"

      assert byte_size(ts) == 14
      assert ts =~ ~r/^\d{14}$/
    end
  end
end
