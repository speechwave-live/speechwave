defmodule Speechwave.ApiVersion do
  @moduledoc """
  The API version a client declares when it connects (see GLOSSARY.md).

  A version covers the wire format only (refusal reasons, reply keys), never
  behaviour. This module owns the supported versions, the default, and the
  validation of a declared version. It knows nothing about channels.

  A client that declares no version is on version 1, the original contract.

  Version 2 differs from version 1 only in refusal reasons: it speaks the
  canonical `connection_limit_reached` and `monthly_session_limit_reached`
  where version 1 says `capacity_reached` and `session_limit_reached`.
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
end
