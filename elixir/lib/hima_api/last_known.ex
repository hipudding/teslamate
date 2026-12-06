defmodule HimaApi.LastKnown do
  @moduledoc """
  为 HIMA 的休眠快照补上最后一次有效的电量/续航/温度。

  HIMA 休眠时 SoC 和续航都是哨兵值。TeslaMate 的
  `restore_last_known_values/2` 只在启动时使用最近 position；运行中收到
  一个最小化的休眠快照后，Web summary 里的电量会被清空。这里在 HIMA
  适配层缓存最后一次有效值，并在后续快照缺字段时补上；不修改 TeslaMate
  的公共休眠逻辑。

  缓存放在 `:persistent_term`，按车辆 id 隔离；进程重启后如果缓存为空，
  会用 `TeslaMate.Log.get_latest_position/1` 从最近的有效 position 冷启动。
  """

  alias TeslaApi.Vehicle, as: TV

  @charge_keys [
    :battery_level,
    :usable_battery_level,
    :ideal_battery_range,
    :est_battery_range,
    :battery_range
  ]
  @climate_keys [:inside_temp, :outside_temp]

  @doc "补齐最后一次有效值；同时把本次有效值写回缓存。"
  def apply(%TV{id: id} = vehicle) do
    key = key(id)
    cache = :persistent_term.get(key, nil) || seed(id)

    cache =
      cache
      |> Map.merge(values(vehicle.charge_state, @charge_keys))
      |> Map.merge(values(vehicle.climate_state, @climate_keys))

    :persistent_term.put(key, cache)

    %{
      vehicle
      | charge_state: fill(vehicle.charge_state, cache, @charge_keys),
        climate_state: fill(vehicle.climate_state, cache, @climate_keys)
    }
  end

  def apply(vehicle), do: vehicle

  defp values(nil, _keys), do: %{}

  defp values(%_{} = state, keys) do
    keys
    |> Map.new(&{&1, Map.get(state, &1)})
    |> reject_nil()
  end

  defp fill(nil, _cache, _keys), do: nil

  defp fill(%_{} = state, cache, keys) do
    Enum.reduce(keys, state, fn key, state ->
      case {Map.get(state, key), Map.get(cache, key)} do
        {nil, value} when not is_nil(value) -> Map.put(state, key, value)
        _ -> state
      end
    end)
  end

  # 进程重启后缓存为空时，用最近一条带续航的 position 冷启动。
  defp seed(nil), do: %{}

  defp seed(id) do
    car = struct(TeslaMate.Log.Car, id: id)

    case TeslaMate.Log.get_latest_position(car) do
      %TeslaMate.Log.Position{} = position ->
        %{
          battery_level: position.battery_level,
          usable_battery_level: position.usable_battery_level,
          ideal_battery_range: miles(position.ideal_battery_range_km),
          est_battery_range: miles(position.est_battery_range_km),
          battery_range: miles(position.rated_battery_range_km),
          inside_temp: position.inside_temp,
          outside_temp: position.outside_temp
        }
        |> reject_nil()

      _ ->
        %{}
    end
  rescue
    _ -> %{}
  end

  defp miles(nil), do: nil

  defp miles(km) when is_number(km) do
    TeslaMate.Convert.km_to_miles(km, 2)
  end

  defp reject_nil(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end

  defp key(id), do: {__MODULE__, id || :unknown}
end
