defmodule Bonfire.Data.Identity.SettingsJSONSerdeDataTest do
  use ExUnit.Case, async: true

  # bucket this into the backend CI leg: bare `ExUnit.Case` skips the tag the extension case templates apply, so without it this also runs in the federation job catch-all
  @moduletag :backend

  import ExUnit.CaptureLog

  alias Bonfire.Data.Identity.SettingsJSONSerdeData

  # the module exists, so only its (unseen) field names can tell if a refused marker created an atom
  @existing_module Atom.to_string(Bonfire.Data.Identity.User)

  # what is left of a row once its refused parts are dropped
  @good %{"bonfire" => %{"ui" => %{"language" => "fr"}}}

  defp unseen_name(prefix), do: "#{prefix}#{System.unique_integer([:positive])}_never_seen"

  defp atom_exists?(name) do
    String.to_existing_atom(name)
    true
  rescue
    ArgumentError -> false
  end

  # the JSON that is stored for the loaded data
  defp dumped(data) do
    {:ok, json} = SettingsJSONSerdeData.dump(data)
    Jason.decode!(json)
  end

  # loads a row, keeping the expected warnings out of the test output
  defp load_quietly(row) do
    {result, _log} = with_log(fn -> SettingsJSONSerdeData.load(row) end)
    result
  end

  test "a tuple whose values are not a list is dropped and logged in full, and the good keys load" do
    bad = %{"__data_type__" => "tuple", "values" => "not a list"}
    key = unseen_name("bad_key_")

    {{:ok, loaded}, log} =
      with_log(fn -> SettingsJSONSerdeData.load(Map.put(@good, key, bad)) end)

    assert loaded.bonfire.ui.language == "fr"
    assert dumped(loaded) == @good

    assert log =~ "Dropped"
    assert log =~ key
    assert log =~ "tuple"
    assert log =~ ~s("values":"not a list")
  end

  test "a dropped part stays gone: reloading the loaded row gives the same row" do
    bad = %{"__data_type__" => unseen_name("Elixir.Bad"), "x" => [1, 2]}
    row = Map.put(@good, unseen_name("bad_key_"), bad)

    {:ok, loaded} = load_quietly(row)
    assert dumped(loaded) == @good

    {:ok, reloaded} = SettingsJSONSerdeData.load(dumped(loaded))
    assert reloaded == loaded
  end

  test "a refused part nested in a good key is dropped, and its siblings load" do
    bad = %{"__data_type__" => unseen_name("Elixir.Bad"), "y" => 1}
    row = %{"bonfire" => %{"ui" => %{"language" => "fr", "other" => bad}}}

    {:ok, loaded} = load_quietly(row)
    assert loaded.bonfire.ui.language == "fr"
    assert dumped(loaded) == @good
  end

  test "an unknown atom, module and field name are not created by loading a refused marker" do
    atom_name = unseen_name("never_seen_atom_")
    module_name = unseen_name("Elixir.NeverSeenModule")
    field_name = unseen_name("never_seen_field_")

    row = %{
      "bonfire" => %{
        "ui" => %{
          "atom" => %{"__data_type__" => "atom", "value" => atom_name},
          "module" => %{"__data_type__" => module_name, "a" => 1},
          "fields" => %{"__data_type__" => @existing_module, field_name => 1}
        }
      }
    }

    {:ok, loaded} = load_quietly(row)

    for name <- [atom_name, module_name, field_name] do
      refute atom_exists?(name), "#{name} was created as an atom"
    end

    assert dumped(loaded) == %{"bonfire" => %{"ui" => %{}}}
  end

  test "a marker nested in a map_set is refused too, and the set is dropped" do
    module_name = unseen_name("Elixir.NeverSeenInSet")
    inner = %{"__data_type__" => module_name, "a" => 1}
    set = %{"__data_type__" => "map_set", "values" => [inner]}
    row = %{"bonfire" => %{"ui" => %{"language" => "fr", "set" => set}}}

    {:ok, loaded} = load_quietly(row)
    refute atom_exists?(module_name)
    assert dumped(loaded) == @good
  end

  test "a marker nested in a tuple is refused, and the whole tuple is dropped" do
    module_name = unseen_name("Elixir.NeverSeenInTuple")
    inner = %{"__data_type__" => module_name, "a" => 1}
    tuple = %{"__data_type__" => "tuple", "values" => [1, inner]}
    row = %{"bonfire" => %{"ui" => %{"language" => "fr", "pair" => tuple}}}

    {:ok, loaded} = load_quietly(row)
    refute atom_exists?(module_name)
    assert dumped(loaded) == @good
  end

  test "a refused part inside a list drops the whole list, and the siblings load" do
    module_name = unseen_name("Elixir.NeverSeenInList")
    list = [1, %{"__data_type__" => module_name}]
    row = %{"bonfire" => %{"ui" => %{"language" => "fr", "items" => list}}}

    {:ok, loaded} = load_quietly(row)
    refute atom_exists?(module_name)
    assert dumped(loaded) == @good
  end

  test "an invalid built-in value is dropped" do
    bad = %{"__data_type__" => "date", "value" => "not a date"}
    row = %{"bonfire" => %{"ui" => %{"language" => "fr", "day" => bad}}}

    {:ok, loaded} = load_quietly(row)
    assert dumped(loaded) == @good
  end

  test "keys load exactly as `input_to_atoms` did: module names, atoms, unknown nested keys" do
    pair = %{
      "__data_type__" => "tuple",
      "values" => [%{"__data_type__" => "atom", "value" => "ui"}, 1]
    }

    row = %{
      "bonfire" => %{
        "ui" => %{
          "Elixir.Bonfire.Data.Identity.User" => %{"language" => "fr"},
          "Bonfire.Data.Identity.Settings" => 1,
          "language" => "fr",
          unseen_name("unseen_nested_") => %{unseen_name("unseen_deeper_") => 2},
          "items" => [%{"language" => "fr"}, 3],
          "pairs" => [pair]
        }
      }
    }

    expected =
      row
      |> then(&JsonSerde.Deserializer.deserialize(&1, &1))
      |> elem(1)
      |> Bonfire.Common.Enums.input_to_atoms(
        discard_unknown_keys: true,
        values: false,
        also_discard_unknown_nested_keys: false
      )

    assert {:ok, ^expected} = SettingsJSONSerdeData.load(row)
    assert %{Bonfire.Data.Identity.User => _} = expected.bonfire.ui
    assert %{Bonfire.Data.Identity.Settings => 1} = expected.bonfire.ui
  end

  test "an unknown top-level key is kept as a string, and all of its content with it" do
    key = "Bonfire.NotLoaded#{System.unique_integer([:positive])}"
    row = Map.put(@good, key, %{"setting" => %{"a" => 1}})

    assert {:ok, loaded} = SettingsJSONSerdeData.load(row)
    assert loaded.bonfire.ui.language == "fr"
    assert is_map(loaded[key])
    assert dumped(loaded) == row
    refute atom_exists?(key)
  end

  test "a stored `__struct__` key never makes a struct" do
    key = unseen_name("some_key_")
    row = %{key => %{"__struct__" => @existing_module, "id" => "x"}}

    assert {:ok, loaded} = SettingsJSONSerdeData.load(row)
    refute is_struct(loaded[key])
    refute Map.has_key?(loaded[key], :__struct__)
    assert loaded[key][:id] == "x"
  end

  test "control: valid markers still decode" do
    row = %{
      "bonfire" => %{
        "ui" => %{
          "date" => %{"__data_type__" => "date", "value" => "2020-01-02"},
          "set" => %{"__data_type__" => "map_set", "values" => ["a", "b"]},
          "pair" => %{
            "__data_type__" => "tuple",
            "values" => [%{"__data_type__" => "atom", "value" => "ui"}, 1]
          }
        }
      }
    }

    assert {:ok, %{bonfire: %{ui: ui}}} = SettingsJSONSerdeData.load(row)
    assert ~D[2020-01-02] in Map.values(ui)
    assert MapSet.new(["a", "b"]) in Map.values(ui)
    assert {:ui, 1} in Map.values(ui)
  end

  test "control: JSON that cannot be decoded loads as empty settings" do
    assert {:ok, %{}} = load_quietly("{not json")
  end
end
