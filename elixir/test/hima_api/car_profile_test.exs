defmodule HimaApi.CarProfileTest do
  use ExUnit.Case, async: false

  alias HimaApi.CarProfile
  alias TeslaApi.Vehicle

  setup do
    id = System.unique_integer([:positive])
    on_exit(fn -> :persistent_term.erase({CarProfile, id}) end)
    %{id: id}
  end

  test "fills missing profile fields from the cache", %{id: id} do
    vehicle = %Vehicle{id: id, profile: %{model: "M7", marketing_name: "问界M7", efficiency: 0.16}}
    CarProfile.remember(vehicle)

    bare = %Vehicle{id: id, profile: %{efficiency: 0.16}}
    filled = CarProfile.fill(bare)

    assert filled.profile[:model] == "M7"
    assert filled.profile[:marketing_name] == "问界M7"
    assert filled.profile[:efficiency] == 0.16
  end

  test "does not overwrite fresh profile values", %{id: id} do
    CarProfile.remember(%Vehicle{id: id, profile: %{model: "M7"}})

    vehicle = %Vehicle{id: id, profile: %{model: "M9"}}
    assert CarProfile.fill(vehicle).profile[:model] == "M9"
  end

  test "leaves a profile without cached fields untouched", %{id: id} do
    vehicle = %Vehicle{id: id, profile: %{model: nil}}
    assert CarProfile.fill(vehicle).profile == %{model: nil}
  end
end
