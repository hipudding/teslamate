defmodule HimaApi.LastKnownTest do
  use ExUnit.Case, async: false

  alias HimaApi.LastKnown
  alias TeslaApi.Vehicle
  alias TeslaApi.Vehicle.State.{Charge, Climate}

  setup do
    id = System.unique_integer([:positive])
    on_exit(fn -> :persistent_term.erase({LastKnown, id}) end)
    %{id: id}
  end

  test "fills missing charge and climate values from the last valid snapshot", %{id: id} do
    first =
      LastKnown.apply(%Vehicle{
        id: id,
        charge_state: %Charge{
          battery_level: 86,
          usable_battery_level: 85,
          ideal_battery_range: 364.0,
          est_battery_range: 350.0,
          battery_range: 428.0
        },
        climate_state: %Climate{inside_temp: 24.0, outside_temp: 18.0}
      })

    assert first.charge_state.battery_level == 86

    second =
      LastKnown.apply(%Vehicle{
        id: id,
        charge_state: %Charge{},
        climate_state: %Climate{}
      })

    assert second.charge_state.battery_level == 86
    assert second.charge_state.usable_battery_level == 85
    assert second.charge_state.ideal_battery_range == 364.0
    assert second.charge_state.est_battery_range == 350.0
    assert second.charge_state.battery_range == 428.0
    assert second.climate_state.inside_temp == 24.0
    assert second.climate_state.outside_temp == 18.0
  end

  test "does not overwrite fresh values", %{id: id} do
    LastKnown.apply(%Vehicle{
      id: id,
      charge_state: %Charge{battery_level: 50, ideal_battery_range: 200.0},
      climate_state: %Climate{inside_temp: 20.0}
    })

    vehicle =
      LastKnown.apply(%Vehicle{
        id: id,
        charge_state: %Charge{battery_level: 60, ideal_battery_range: 240.0},
        climate_state: %Climate{inside_temp: 25.0}
      })

    assert vehicle.charge_state.battery_level == 60
    assert vehicle.charge_state.ideal_battery_range == 240.0
    assert vehicle.climate_state.inside_temp == 25.0
  end
end
