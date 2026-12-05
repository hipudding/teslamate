defmodule HimaApi.ProbeTest do
  use ExUnit.Case, async: true

  alias HimaApi.Probe

  test "extracts the raw timing and position fields" do
    dynamic = %{
      "lastUpdatedAt" => 1_700_000_030_000,
      "vehicleStatus" => %{
        "lastUpdatedAt" => 1_700_000_029_000,
        "speed" => "36",
        "totalMileage" => 12_345.6,
        "gearSignal" => 14
      },
      "location" => %{
        "lastUpdatedAt" => 1_700_000_030_500,
        "gpsTime" => 1_700_000_030,
        "location" => %{
          "latitude" => 22.5,
          "longitude" => 113.5,
          "validFlag" => 1
        }
      }
    }

    sample = Probe.sample(dynamic)

    assert sample.top == 1_700_000_030_000
    assert sample.loc == 1_700_000_030_500
    assert sample.gps == 1_700_000_030_000
    assert sample.vs == 1_700_000_029_000
    assert sample.lat == 22.5
    assert sample.lon == 113.5
    assert sample.speed == 36.0
    assert sample.odometer == 12_345.6
    assert sample.gear == 14
    assert sample.gps_valid == 1
  end

  test "returns an empty map for a non-map payload" do
    assert Probe.sample(nil) == %{}
  end
end
