defmodule PhxGenPasskey.InjectorTest do
  use ExUnit.Case, async: true

  alias PhxGenPasskey.Injector
  alias PhxGenPasskey.Test.SampleFiles

  describe "split_with_self/2" do
    test "returns {before, pattern, after} when pattern found" do
      assert {"hello ", "SPLIT", " world"} = Injector.split_with_self("hello SPLIT world", "SPLIT")
    end

    test "returns :error when pattern absent" do
      assert :error = Injector.split_with_self("hello world", "NOPE")
    end

    test "pattern at start of string" do
      assert {"", "X", " tail"} = Injector.split_with_self("X tail", "X")
    end

    test "pattern at end of string" do
      assert {"head ", "X", ""} = Injector.split_with_self("head X", "X")
    end
  end

  describe "inject_before_final_end/3" do
    test "injects snippet before the final end" do
      content = "defmodule Foo do\n  def bar, do: :ok\nend\n"
      snippet = "\n  def baz, do: :new\n"
      {:ok, result} = Injector.inject_before_final_end(content, snippet, "def baz")
      assert result =~ "def baz, do: :new"
      assert String.ends_with?(result, "end\n")
      assert result =~ "def bar, do: :ok"
    end

    test "returns :already_present when marker is in content" do
      content = "defmodule Foo do\n  def baz, do: :exists\nend\n"
      assert :already_present = Injector.inject_before_final_end(content, "  def baz, do: :new\n", "def baz")
    end

    test "handles content with trailing whitespace" do
      content = "defmodule Foo do\nend   \n"
      {:ok, result} = Injector.inject_before_final_end(content, "\n  def new_fn, do: :ok\n", "new_fn")
      assert String.ends_with?(result, "end\n")
    end

    test "only trims trailing end — nested modules are preserved" do
      content = """
      defmodule Outer do
        defmodule Inner do
          def foo, do: :ok
        end
      end
      """
      {:ok, result} = Injector.inject_before_final_end(content, "\n  def bar, do: :new\n", "bar")
      assert result =~ "defmodule Inner"
      assert result =~ "def bar, do: :new"
      assert String.ends_with?(result, "end\n")
    end
  end

  describe "maybe_inject_before_final_end/3" do
    test "injects when marker absent" do
      content = "defmodule Foo do\nend\n"
      result = Injector.maybe_inject_before_final_end(content, "\n  def added, do: :ok\n", "def added")
      assert result =~ "def added, do: :ok"
      assert String.ends_with?(result, "end\n")
    end

    test "returns content unchanged when marker already present" do
      content = "defmodule Foo do\n  def added, do: :ok\nend\n"
      result = Injector.maybe_inject_before_final_end(content, "\n  def added, do: :new\n", "def added")
      assert result == content
    end
  end

  describe "inject_after_pattern/4" do
    test "inserts dep after deps list opening" do
      content = SampleFiles.mix_exs()
      pattern = "defp deps do\n    [\n"
      to_inject = ~s|      {:wax_, "~> 0.7"},\n|
      {:ok, result} = Injector.inject_after_pattern(content, pattern, to_inject, "wax_")
      assert result =~ ~s|{:wax_, "~> 0.7"}|
      assert result =~ "{:phoenix,"
    end

    test "returns :already_present when idempotency_marker exists" do
      content = ~s|defp deps do\n    [\n      {:wax_, "~> 0.7"},\n    ]\n  end\n|
      assert :already_present =
               Injector.inject_after_pattern(content, "defp deps do\n    [\n", "ignored\n", "wax_")
    end

    test "returns {:error, :pattern_not_found} when pattern absent" do
      content = "defmodule MyApp.MixProject do\nend\n"
      assert {:error, :pattern_not_found} =
               Injector.inject_after_pattern(content, "no_such_pattern", "x", "marker")
    end
  end

  describe "inject_before_pattern/4" do
    test "injects snippet immediately before the pattern" do
      content = SampleFiles.login_live_ex()
      snippet = "        <p>passkey link</p>\n"
      {:ok, result} = Injector.inject_before_pattern(content, "</Layouts.app>", snippet, "passkey link")
      assert result =~ "passkey link"
      passkey_pos = :binary.match(result, "passkey link") |> elem(0)
      layout_close_pos = :binary.match(result, "</Layouts.app>") |> elem(0)
      assert passkey_pos < layout_close_pos
    end

    test "returns :already_present when idempotency_marker is in content" do
      content = SampleFiles.login_live_ex() <> "log-in/passkey"
      assert :already_present =
               Injector.inject_before_pattern(content, "</Layouts.app>", "snippet", "log-in/passkey")
    end

    test "returns {:error, :pattern_not_found} when pattern absent" do
      content = "defmodule Foo do\nend\n"
      assert {:error, :pattern_not_found} =
               Injector.inject_before_pattern(content, "</Layouts.app>", "snippet", "marker")
    end

    test "injects passkey login link before </Layouts.app> in login.ex" do
      content = SampleFiles.login_live_ex()
      snippet = ~s(        <p class="text-sm text-center mt-4">\n          <.link navigate={~p"/users/log-in/passkey"}>Log in with passkey</.link>\n        </p>\n)
      {:ok, result} = Injector.inject_before_pattern(content, "</Layouts.app>", snippet, "log-in/passkey")
      assert result =~ "log-in/passkey"
      assert result =~ "</Layouts.app>"
      refute String.contains?(result |> String.split("</Layouts.app>") |> hd(), "</Layouts.app>")
    end

    test "injects passkey settings link before </Layouts.app> in settings.ex" do
      content = SampleFiles.settings_live_ex()
      snippet = ~s(        <p class="text-sm mt-4">\n          <.link navigate={~p"/users/settings/passkeys"}>Manage passkeys</.link>\n        </p>\n)
      {:ok, result} = Injector.inject_before_pattern(content, "</Layouts.app>", snippet, "settings/passkeys")
      assert result =~ "settings/passkeys"
      assert result =~ "</Layouts.app>"
    end

    test "is idempotent — second call returns :already_present" do
      content = SampleFiles.login_live_ex()
      snippet = "        <p>passkey link</p>\n"
      {:ok, once} = Injector.inject_before_pattern(content, "</Layouts.app>", snippet, "passkey link")
      assert :already_present = Injector.inject_before_pattern(once, "</Layouts.app>", snippet, "passkey link")
    end
  end

  describe "inject_inside_live_session/4" do
    test "injects login LiveView as the first route inside live_session :current_user" do
      content = SampleFiles.router_ex()
      route_line = ~s(      live "/users/log-in/passkey", UserLive.PasskeyLogin, :new\n)
      result = Injector.inject_inside_live_session(content, "current_user", route_line, "PasskeyLogin")
      # Route is inside the block
      assert result =~ "PasskeyLogin"
      # Verify it's first: PasskeyLogin appears before the existing routes in the block
      passkey_pos = :binary.match(result, "PasskeyLogin") |> elem(0)
      login_pos = :binary.match(result, ~s(live "/users/log-in")) |> elem(0)
      assert passkey_pos < login_pos
    end

    test "literal route appears before wildcard :token route (phx.gen.auth ordering)" do
      # Simulate a router where phx.gen.auth already put /:token before our route
      content = SampleFiles.router_with_token_ex()
      route_line = ~s(      live "/users/log-in/passkey", UserLive.PasskeyLogin, :new\n)
      result = Injector.inject_inside_live_session(content, "current_user", route_line, "PasskeyLogin")
      # PasskeyLogin must appear before the :token wildcard route
      passkey_pos = :binary.match(result, "PasskeyLogin") |> elem(0)
      token_pos = :binary.match(result, ":token") |> elem(0)
      assert passkey_pos < token_pos
    end

    test "injects management LiveView inside live_session :require_authenticated_user block" do
      content = SampleFiles.router_ex()
      route_line = ~s(      live "/users/settings/passkeys", UserLive.PasskeyManagementLive, :index\n)
      result = Injector.inject_inside_live_session(content, "require_authenticated_user", route_line, "PasskeyManagementLive")
      assert result =~ "PasskeyManagementLive"
      # Route must be inside the live_session block — verify it's before the live_session's end
      [_before_ls, after_ls] = String.split(result, "live_session :require_authenticated_user,", parts: 2)
      [inside_block | _] = String.split(after_ls, " do\n", parts: 2) |> tl()
      assert inside_block =~ "PasskeyManagementLive"
    end

    test "is idempotent — second call returns content unchanged" do
      content = SampleFiles.router_ex()
      route_line = ~s(      live "/users/log-in/passkey", UserLive.PasskeyLogin, :new\n)
      once = Injector.inject_inside_live_session(content, "current_user", route_line, "PasskeyLogin")
      twice = Injector.inject_inside_live_session(once, "current_user", route_line, "PasskeyLogin")
      assert once == twice
    end

    test "falls back gracefully when live_session name not found" do
      content = SampleFiles.router_ex()
      route_line = ~s(      live "/users/settings/xyz", UserLive.SomeLive, :index\n)
      result = Injector.inject_inside_live_session(content, "nonexistent_session", route_line, "SomeLive")
      assert result =~ "SomeLive"
    end
  end
end
