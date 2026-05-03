defmodule PhxGenPasskey.Test.SampleFiles do
  def mix_exs, do: """
  defmodule MyApp.MixProject do
    use Mix.Project
    defp deps do
      [
        {:phoenix, "~> 1.7"},
      ]
    end
  end
  """

  # User schema with integer (bigint) primary key — default phx.gen.auth output.
  def user_schema_integer_pk_ex, do: """
  defmodule MyApp.Accounts.User do
    use Ecto.Schema

    schema "users" do
      field :email, :string
      timestamps(type: :utc_datetime)
    end
  end
  """

  # User schema with UUID primary key — projects configured with binary_id.
  def user_schema_uuid_pk_ex, do: """
  defmodule MyApp.Accounts.User do
    use Ecto.Schema

    @primary_key {:id, :binary_id, autogenerate: true}
    @foreign_key_type :binary_id
    schema "users" do
      field :email, :string
      timestamps(type: :utc_datetime)
    end
  end
  """

  def accounts_ex, do: """
  defmodule MyApp.Accounts do
    import Ecto.Query
    alias MyApp.Repo

    def get_user_by_email(email), do: nil
    def get_user!(id), do: nil
  end
  """

  def session_controller_ex, do: """
  defmodule MyAppWeb.UserSessionController do
    use MyAppWeb, :controller
    alias MyApp.Accounts
    alias MyAppWeb.UserAuth

    def create(conn, params), do: conn
  end
  """

  # Router fixture that includes the /:token wildcard route that phx.gen.auth generates
  # in live_session :current_user. Used to test that our literal /passkey route is
  # injected before the wildcard so Phoenix matches it correctly.
  def router_with_token_ex, do: """
  defmodule MyAppWeb.Router do
    use MyAppWeb, :router

    scope "/", MyAppWeb do
      pipe_through [:browser]

      live_session :current_user,
        on_mount: [{MyAppWeb.UserAuth, :mount_current_scope}] do
        live "/users/register", UserLive.Registration, :new
        live "/users/log-in", UserLive.Login, :new
        live "/users/log-in/:token", UserLive.Confirmation, :new
      end

      post "/users/log-in", UserSessionController, :create
      delete "/users/log-out", UserSessionController, :delete
    end
  end
  """

  # Minimal login LiveView mirroring phx.gen.auth output. Used to test passkey link injection.
  def login_live_ex, do: """
  defmodule MyAppWeb.UserLive.Login do
    use MyAppWeb, :live_view

    def render(assigns) do
      ~H\"\"\"
      <Layouts.app flash={@flash} current_scope={@current_scope}>
        <div class="mx-auto max-w-sm">
          <.header>Log in</.header>
        </div>
      </Layouts.app>
      \"\"\"
    end
  end
  """

  # Minimal settings LiveView mirroring phx.gen.auth output. Used to test passkey link injection.
  def settings_live_ex, do: """
  defmodule MyAppWeb.UserLive.Settings do
    use MyAppWeb, :live_view

    def render(assigns) do
      ~H\"\"\"
      <Layouts.app flash={@flash} current_scope={@current_scope}>
        <div class="mx-auto max-w-sm">
          <.header>Settings</.header>
        </div>
      </Layouts.app>
      \"\"\"
    end
  end
  """

  # app.js with an inline hooks object — PasskeyRegister/PasskeyAuthenticate should be prepended.
  def app_js_with_hooks_ex, do: """
  import {Socket} from "phoenix"
  import {LiveSocket} from "phoenix_live_view"
  import topbar from "../vendor/topbar"

  let csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
  let liveSocket = new LiveSocket("/live", Socket, {
    params: {_csrf_token: csrfToken},
    hooks: {...colocatedHooks}
  })
  liveSocket.connect()
  """

  # app.js with no hooks key — a new hooks entry should be injected before }).
  def app_js_no_hooks_ex, do: """
  import {Socket} from "phoenix"
  import {LiveSocket} from "phoenix_live_view"
  import topbar from "../vendor/topbar"

  let csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
  let liveSocket = new LiveSocket("/live", Socket, {
    params: {_csrf_token: csrfToken}
  })
  liveSocket.connect()
  """

  # Minimal router mirroring phx.gen.auth output for User schema.
  # Includes live_session blocks so inject_inside_live_session tests are realistic.
  def router_ex, do: """
  defmodule MyAppWeb.Router do
    use MyAppWeb, :router

    pipeline :browser do
      plug :accepts, ["html"]
      plug :fetch_current_scope_for_user
    end

    scope "/", MyAppWeb do
      pipe_through [:browser, :require_authenticated_user]

      live_session :require_authenticated_user,
        on_mount: [{MyAppWeb.UserAuth, :require_authenticated}] do
        live "/users/settings", UserLive.Settings, :edit
      end

      post "/users/update-password", UserSessionController, :update_password
    end

    scope "/", MyAppWeb do
      pipe_through [:browser]

      live_session :current_user,
        on_mount: [{MyAppWeb.UserAuth, :mount_current_scope}] do
        live "/users/register", UserLive.Registration, :new
        live "/users/log-in", UserLive.Login, :new
      end

      post "/users/log-in", UserSessionController, :create
      delete "/users/log-out", UserSessionController, :delete
    end
  end
  """
end
