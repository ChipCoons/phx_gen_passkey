defmodule PhxGenPasskey.TemplateTest do
  use ExUnit.Case, async: true

  @assigns [
    otp_app: "my_app",
    app_module: "MyApp",
    web_module: "MyAppWeb",
    context: "Accounts",
    user_schema: "User",
    plural: "users",
    schema_singular: "user",
    rp_name: "My App",
    rp_id: "localhost",
    user_pk_type: :id
  ]

  defp template_dir do
    Path.expand("../../priv/templates/phx.gen.passkey", __DIR__)
  end

  defp render(template_file) do
    path = Path.join(template_dir(), template_file)
    EEx.eval_file(path, @assigns)
  end

  @eex_templates ~w(
    passkey_credential.ex.eex
    passkey_migration.exs.eex
    passkey_controller.ex.eex
    passkey_login_live.ex.eex
    passkey_management_live.ex.eex
    context_functions.ex.eex
    session_controller_function.ex.eex
  )

  for template <- @eex_templates do
    describe template do
      test "renders without raising" do
        assert is_binary(render(unquote(template)))
      end

      test "contains app_module substitution" do
        result = render(unquote(template))
        assert result =~ "MyApp"
        refute result =~ "<%= app_module %>"
      end

      test "contains no raw EEx open tags" do
        result = render(unquote(template))
        refute result =~ "<%=", "Found unrendered <%= in #{unquote(template)}"
      end
    end
  end

  describe "web_module substitution" do
    for template <- ~w(passkey_controller.ex.eex passkey_login_live.ex.eex passkey_management_live.ex.eex) do
      test "#{template} contains web_module" do
        result = render(unquote(template))
        assert result =~ "MyAppWeb"
      end
    end
  end

  describe "passkey_hook.js" do
    test "file exists at template_dir" do
      assert File.exists?(Path.join(template_dir(), "passkey_hook.js"))
    end

    test "exports PasskeyRegister" do
      content = File.read!(Path.join(template_dir(), "passkey_hook.js"))
      assert content =~ "PasskeyRegister"
    end

    test "exports PasskeyAuthenticate" do
      content = File.read!(Path.join(template_dir(), "passkey_hook.js"))
      assert content =~ "PasskeyAuthenticate"
    end

    test "uses navigator.credentials.create for registration" do
      content = File.read!(Path.join(template_dir(), "passkey_hook.js"))
      assert content =~ "navigator.credentials.create"
    end

    test "uses navigator.credentials.get for authentication" do
      content = File.read!(Path.join(template_dir(), "passkey_hook.js"))
      assert content =~ "navigator.credentials.get"
    end
  end

  describe "context_functions content" do
    test "contains all 8 function definitions" do
      result = render("context_functions.ex.eex")
      assert result =~ "def create_passkey_registration_challenge"
      assert result =~ "def register_passkey"
      assert result =~ "def create_passkey_authentication_challenge"
      assert result =~ "def authenticate_with_passkey"
      assert result =~ "def list_passkeys"
      assert result =~ "def delete_passkey"
      assert result =~ "def update_passkey_label"
    end
  end

  describe "user_pk_type — migration and schema" do
    defp render_with_pk(template_file, pk_type) do
      path = Path.join(Path.expand("../../priv/templates/phx.gen.passkey", __DIR__), template_file)
      EEx.eval_file(path, Keyword.put(@assigns, :user_pk_type, pk_type))
    end

    test "migration uses :id for integer PK projects" do
      result = render_with_pk("passkey_migration.exs.eex", :id)
      assert result =~ "type: :id"
      refute result =~ "type: :binary_id"
    end

    test "migration uses :binary_id for UUID PK projects" do
      result = render_with_pk("passkey_migration.exs.eex", :binary_id)
      assert result =~ "type: :binary_id"
      refute result =~ "type: :id"
    end

    test "schema sets @foreign_key_type :id for integer PK projects" do
      result = render_with_pk("passkey_credential.ex.eex", :id)
      assert result =~ "@foreign_key_type :id"
      refute result =~ "@foreign_key_type :binary_id"
    end

    test "schema sets @foreign_key_type :binary_id for UUID PK projects" do
      result = render_with_pk("passkey_credential.ex.eex", :binary_id)
      assert result =~ "@foreign_key_type :binary_id"
      refute result =~ "@foreign_key_type :id"
    end

    test "pk_type detection: no @primary_key in schema defaults to :id" do
      content = PhxGenPasskey.Test.SampleFiles.user_schema_integer_pk_ex()
      refute content =~ ":binary_id"
      refute content =~ "Ecto.UUID"
    end

    test "pk_type detection: @primary_key with :binary_id detected" do
      content = PhxGenPasskey.Test.SampleFiles.user_schema_uuid_pk_ex()
      assert content =~ ":binary_id"
    end
  end

  describe "passkey_credential schema fields" do
    test "contains all required fields" do
      result = render("passkey_credential.ex.eex")
      assert result =~ ":credential_id"
      assert result =~ ":public_key_spki"
      assert result =~ ":sign_count"
      assert result =~ ":aaguid"
      assert result =~ ":label"
      assert result =~ ":last_used_at"
    end
  end
end
