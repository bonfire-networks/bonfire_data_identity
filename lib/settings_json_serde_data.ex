defmodule Bonfire.Data.Identity.SettingsJSONSerdeData do
  @moduledoc """
  A custom Ecto type (based on `EctoSparkles.JSONSerdeData`) for handling the serialization of arbitrary data types stored as JSON data in the database. Requires the underlying DB field to be a map / JSONB field.
  """
  use Ecto.Type
  import Untangle

  def type, do: :map

  @doc """
  Provides custom casting rules for params. Nothing changes here.
  We only need to handle deserialization.
  """
  def cast(:any, term), do: {:ok, term}
  def cast(term), do: {:ok, term}

  @doc """
  Convert the JSON binary value from the database back to the desired term.

  The decoding is `EctoSparkles.JSONSerdeData.safe_load/1`: the stored data cannot create atoms, structs or load modules, and any part of the row that cannot be decoded safely is dropped and logged in full (its path, the refused marker and its raw JSON, so it can be restored by hand), while every other stored key loads normally. The next save of the row removes the dropped parts from the database. See there for what is refused. The type does not get the row, so the row id and scope are not in that log.

  The keys of every map are converted to existing atoms where possible (`keys: :existing_atoms`), and the others stay strings, so the settings of an extension that is not loaded are kept.

  If the stored JSON is not valid JSON, the row is not a plain map holding the refused part, or decoding fails, the error is logged and an empty map is loaded, so one bad row does not crash the page.
  """
  # TODO: surface dropped settings to instance admins (a notification or a settings page) instead of only logging them
  # Atom keys come back through the `keys: :existing_atoms` option rather than JsonSerde's open atom-keys PR (https://github.com/bbalser/json_serde/pull/10): that one stores atom keys with a `__is_atom__` suffix and decodes them with `String.to_atom/1`, which would let stored data create atoms, and it is switched on app-wide
  # TODO: if exact atom-key round-trips are ever needed, a version of that PR decoding with `String.to_existing_atom/1` (in a fork of json_serde) would do it safely
  def load(json) do
    case EctoSparkles.JSONSerdeData.safe_load(json, keys: :existing_atoms) do
      {:ok, _} = ok -> ok
      {:error, reason} -> load_failed(reason)
    end
  end

  defp load_failed(reason) do
    error(reason, "Could not load the stored settings, using empty settings instead")
    {:ok, %{}}
  end

  @doc """
  Converting the data structure to a JSON binary for storage.
  """
  def dump(term), do: JsonSerde.serialize(term)
end
