defmodule Speechwave.ApiVersion do
  @moduledoc """
  The API version a client declares when it connects (see GLOSSARY.md).

  A version covers the wire format only (refusal reasons, reply keys), never
  behaviour. This module owns the supported versions, the default, and the
  validation of a declared version. It knows nothing about channels.

  A client that declares no version is on version 1, the original contract.

  Version 2 differs from version 1 in two places. Refusal reasons: it speaks
  the canonical `connection_limit_reached` and `monthly_session_limit_reached`
  where version 1 says `capacity_reached` and `session_limit_reached`. Join
  reply keys: it speaks the canonical `reaction_overlay_*` and `fireworks_*`
  names where version 1 says `overlay_*` and `firework_*`.
  """

  @supported [1, 2]
  @default 1

  # Canonical refusal reasons: the names the channel uses internally (they
  # follow GLOSSARY.md). Each version translates them for the wire.
  @refusal_reasons ~w(
    not_found
    unauthorized
    failed
    unsupported_api_version
    connection_limit_reached
    monthly_session_limit_reached
  )

  # Version 1 is today's contract. Every canonical reason is listed so a
  # missing translation is a test failure, not a silent pass-through.
  @v1_refusal_reasons %{
    "not_found" => "not_found",
    "unauthorized" => "unauthorized",
    "failed" => "failed",
    "unsupported_api_version" => "unsupported_api_version",
    "connection_limit_reached" => "capacity_reached",
    "monthly_session_limit_reached" => "session_limit_reached"
  }

  # Version 1 join reply key names for the Reaction overlay size settings and
  # the Reaction overlay and Fireworks tuning. Version 2 uses the canonical
  # names unchanged.
  @v1_settings_keys %{reaction_overlay_size_percent: :overlay_size_percent}

  @v1_tuning_keys %{
    default_reaction_overlay_size_percent: :default_overlay_size_percent,
    min_reaction_overlay_size_percent: :min_overlay_size_percent,
    reaction_overlay_margin_px: :overlay_margin_px,
    fireworks_font_size_ratio: :firework_font_size_ratio,
    fireworks_center_x_ratio: :firework_center_x_ratio,
    fireworks_center_y_ratio: :firework_center_y_ratio,
    fireworks_spread_min_ratio: :firework_spread_min_ratio,
    fireworks_spread_range_ratio: :firework_spread_range_ratio
  }

  @doc "Versions the server currently speaks."
  def supported, do: @supported

  @doc "The version assumed for a client that declares none."
  def default, do: @default

  @doc """
  Reads the declared version from join params.

  Returns `{:ok, version}` when absent (the default) or supported, and
  `{:error, {:unsupported, declared}}` for anything else, including
  non-integers.
  """
  def fetch(params) when is_map(params) do
    case Map.fetch(params, "api_version") do
      :error -> {:ok, @default}
      {:ok, version} when version in @supported -> {:ok, version}
      {:ok, other} -> {:error, {:unsupported, other}}
    end
  end

  @doc "The canonical refusal reasons the channel may send."
  def refusal_reasons, do: @refusal_reasons

  @doc """
  Translates a canonical refusal reason into the string a client on
  `version` understands. Version 2 speaks the canonical names.
  """
  def refusal_reason(reason, 1) when is_map_key(@v1_refusal_reasons, reason),
    do: Map.fetch!(@v1_refusal_reasons, reason)

  def refusal_reason(reason, 2) when reason in @refusal_reasons, do: reason

  def refusal_reason(reason, version) do
    raise ArgumentError,
          "no translation for refusal reason #{inspect(reason)} in API version #{inspect(version)}"
  end

  @doc """
  Translates a join reply built with canonical keys (`%{settings: ..., tuning: ...}`)
  into the keys a client on `version` understands. Keys not listed for a
  version pass through unchanged.
  """
  def join_reply(%{settings: settings, tuning: tuning} = reply, 1) do
    %{
      reply
      | settings: rename_keys(settings, @v1_settings_keys),
        tuning: rename_keys(tuning, @v1_tuning_keys)
    }
  end

  def join_reply(reply, 2), do: reply

  defp rename_keys(map, renames) do
    Map.new(map, fn {key, value} -> {Map.get(renames, key, key), value} end)
  end
end
