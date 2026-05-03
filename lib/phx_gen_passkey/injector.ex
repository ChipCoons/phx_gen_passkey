defmodule PhxGenPasskey.Injector do
  @moduledoc """
  Pure string-manipulation helpers for injecting generated code into existing files.
  No filesystem access — all functions take and return strings.
  """

  @doc """
  Splits `string` at the first occurrence of `pattern`, returning
  `{before, pattern, after}`. Returns `:error` when not found.
  """
  @spec split_with_self(String.t(), String.t()) ::
          {String.t(), String.t(), String.t()} | :error
  def split_with_self(string, pattern) do
    case :binary.split(string, pattern) do
      [left, right] -> {left, pattern, right}
      [_] -> :error
    end
  end

  @doc """
  Injects `snippet` before the final `end` of `content`.

  Returns `{:ok, new_content}` or `:already_present` when
  `idempotency_marker` is already in `content`.
  """
  @spec inject_before_final_end(String.t(), String.t(), String.t()) ::
          {:ok, String.t()} | :already_present
  def inject_before_final_end(content, snippet, idempotency_marker) do
    if String.contains?(content, idempotency_marker) do
      :already_present
    else
      new_content =
        content
        |> String.trim_trailing()
        |> String.trim_trailing("end")
        |> Kernel.<>(snippet)
        |> Kernel.<>("end\n")

      {:ok, new_content}
    end
  end

  @doc """
  Passthrough variant of `inject_before_final_end/3`.
  Returns `content` unchanged when marker is already present,
  otherwise injects. Suitable for chaining router injections.
  """
  @spec maybe_inject_before_final_end(String.t(), String.t(), String.t()) :: String.t()
  def maybe_inject_before_final_end(content, snippet, idempotency_marker) do
    if String.contains?(content, idempotency_marker) do
      content
    else
      content
      |> String.trim_trailing()
      |> String.trim_trailing("end")
      |> Kernel.<>(snippet)
      |> Kernel.<>("end\n")
    end
  end

  @doc """
  Injects `to_inject` immediately before the first occurrence of `pattern`.

  Returns `{:ok, new_content}`, `:already_present`, or
  `{:error, :pattern_not_found}`.
  """
  @spec inject_before_pattern(String.t(), String.t(), String.t(), String.t()) ::
          {:ok, String.t()} | :already_present | {:error, :pattern_not_found}
  def inject_before_pattern(content, pattern, to_inject, idempotency_marker) do
    cond do
      String.contains?(content, idempotency_marker) ->
        :already_present

      String.contains?(content, pattern) ->
        [left, right] = String.split(content, pattern, parts: 2)
        {:ok, left <> to_inject <> pattern <> right}

      true ->
        {:error, :pattern_not_found}
    end
  end

  @doc """
  Injects `to_inject` immediately after the first occurrence of `pattern`.

  Returns `{:ok, new_content}`, `:already_present`, or
  `{:error, :pattern_not_found}`.
  """
  @spec inject_after_pattern(String.t(), String.t(), String.t(), String.t()) ::
          {:ok, String.t()} | :already_present | {:error, :pattern_not_found}
  def inject_after_pattern(content, pattern, to_inject, idempotency_marker) do
    cond do
      String.contains?(content, idempotency_marker) ->
        :already_present

      String.contains?(content, pattern) ->
        [left, right] = String.split(content, pattern, parts: 2)
        {:ok, left <> pattern <> to_inject <> right}

      true ->
        {:error, :pattern_not_found}
    end
  end

  @doc """
  Injects `route_line` as the first route inside the named `live_session` block.

  Locates `live_session :<live_session_name>,` in the router content, then splits
  on the ` do\\n` that ends the live_session declaration. The route is inserted
  immediately after that `do\\n`, making it the first route in the block.

  Inserting first (rather than last) ensures literal routes like
  `/users/log-in/passkey` appear before wildcard routes like `/users/log-in/:token`
  that `phx.gen.auth` may have already generated in the same block.

  Falls back to `maybe_inject_before_final_end/3` (appending at router end)
  when the `live_session` block or its opening `do` cannot be found, and
  prints a yellow notice so the developer knows manual placement is needed.
  """
  @spec inject_inside_live_session(String.t(), String.t(), String.t(), String.t()) :: String.t()
  def inject_inside_live_session(content, live_session_name, route_line, idempotency_marker) do
    if String.contains?(content, idempotency_marker) do
      content
    else
      anchor = "live_session :#{live_session_name},"

      case split_with_self(content, anchor) do
        {before, splitter, after_anchor} ->
          case split_with_self(after_anchor, " do\n") do
            {options, do_marker, body} ->
              before <> splitter <> options <> do_marker <> route_line <> body

            :error ->
              Mix.shell().info([
                :yellow,
                "* could not find opening `do` for live_session :#{live_session_name} ",
                :reset,
                "— appending route at router end (move it manually into the live_session block)"
              ])

              maybe_inject_before_final_end(content, route_line, idempotency_marker)
          end

        :error ->
          Mix.shell().info([
            :yellow,
            "* live_session :#{live_session_name} not found in router ",
            :reset,
            "— appending route at router end (move it manually into the correct live_session block)"
          ])

          maybe_inject_before_final_end(content, route_line, idempotency_marker)
      end
    end
  end
end
