defmodule HimaApi.ChargeEnergyTest do
  use ExUnit.Case, async: false

  alias HimaApi.ChargeEnergy

  setup do
    id = System.unique_integer([:positive])
    on_exit(fn -> :persistent_term.erase({ChargeEnergy, id}) end)
    %{id: id}
  end

  # 100 kW × 5 s = 0.1389 kWh
  test "integrates charger power over time", %{id: id} do
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 1_000) == 0.0
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 6_000) == 0.139
    assert ChargeEnergy.estimate(id, 60.0, "Charging", 11_000) == 0.222
  end

  test "is idempotent for the same snapshot timestamp", %{id: id} do
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 1_000) == 0.0
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 6_000) == 0.139
    assert ChargeEnergy.estimate(id, 999.0, "Charging", 6_000) == 0.139
  end

  test "ignores stale snapshots and zero/missing power", %{id: id} do
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 1_000) == 0.0
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 6_000) == 0.139
    assert ChargeEnergy.estimate(id, 999.0, "Charging", 5_000) == 0.139
    assert ChargeEnergy.estimate(id, nil, "Charging", 11_000) == 0.139
    assert ChargeEnergy.estimate(id, 0.0, "Charging", 16_000) == 0.139
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 21_000) == 0.278
  end

  test "keeps the final value while plugged and resets on disconnect", %{id: id} do
    ChargeEnergy.estimate(id, 100.0, "Charging", 1_000)
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 6_000) == 0.139
    assert ChargeEnergy.estimate(id, 0.0, "Complete", 11_000) == 0.139
    assert ChargeEnergy.estimate(id, 0.0, "Disconnected", 16_000) == nil
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 21_000) == 0.0
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 26_000) == 0.139
  end

  test "does not carry energy into a new session after Complete", %{id: id} do
    ChargeEnergy.estimate(id, 100.0, "Charging", 1_000)
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 6_000) == 0.139
    assert ChargeEnergy.estimate(id, 0.0, "Complete", 11_000) == 0.139
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 60_000) == 0.0
    assert ChargeEnergy.estimate(id, 100.0, "Charging", 65_000) == 0.139
  end

  test "returns nil without an active charging session", %{id: id} do
    assert ChargeEnergy.estimate(id, 100.0, nil, 1_000) == nil
    assert ChargeEnergy.estimate(id, 100.0, "Disconnected", 1_000) == nil
  end
end
