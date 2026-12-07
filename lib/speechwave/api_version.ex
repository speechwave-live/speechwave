defmodule Speechwave.ApiVersion do
  @moduledoc """
  The API version a client declares when it connects (see GLOSSARY.md).

  A version covers the wire format only (refusal reasons, reply keys), never
  behaviour. This module owns the supported versions, the default, and the
  validation of a declared version. It knows nothing about channels.

  A client that declares no version is on version 1, today's contract.
  """

  @supported [1]
  @default 1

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
end
