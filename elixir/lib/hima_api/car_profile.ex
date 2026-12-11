defmodule HimaApi.CarProfile do
  @moduledoc """
  HIMA 车型/外观元数据缓存（不修改 TeslaMate 公共代码）。

  背景：HIMA 凭据包不一定包含车型字段。TeslaMate 在车辆上线时会调用
  `identify/1` 用 `vehicle_config` 生成 Tesla 风格的车辆属性（HIMA 的
  `car_type = "HIMA"` 映射不出型号，`model` 为 nil），随后 `update_car`
  会把这些 nil 写回 `cars` 表，把登录时由 HIMA 车辆管理接口补全的车型
  覆盖掉。

  `identify/1` 会再合并 `profile_attributes(vehicle)`，且只取非空值。
  因此只要 HIMA 适配层让每次快照的 `profile` 都带上已知的车型字段，
  公共逻辑就会保留它们，无需改动 `lib/teslamate`。

  缓存放在 `:persistent_term`，按车辆 id 隔离：
    * `list/1` 补全车型后调用 `remember/1` 写入缓存；
    * `get/2` 构建快照后调用 `fill/1`，把缓存中缺失的字段补回 profile；
    * 缓存为空时从 `cars` 表冷启动一次。
  """

  alias TeslaApi.Vehicle, as: TV

  @fields ~w(model trim_badging marketing_name exterior_color wheel_type spoiler_type)a

  @doc "缓存车辆已补全的车型/外观字段，返回原 vehicle。"
  def remember(%TV{id: id} = vehicle) do
    values = profile_values(vehicle)

    if map_size(values) > 0 do
      :persistent_term.put(key(id), values)
    end

    vehicle
  end

  @doc "把缓存中缺失的车型/外观字段补进 profile，返回更新后的 vehicle。"
  def fill(%TV{id: id} = vehicle) do
    cache = :persistent_term.get(key(id), nil) || seed(id)
    profile = (vehicle.profile || %{}) |> merge_missing(cache)
    %{vehicle | profile: profile}
  end

  defp profile_values(%TV{profile: profile}) when is_map(profile) do
    profile
    |> Map.take(@fields)
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
  end

  defp profile_values(_), do: %{}

  defp merge_missing(profile, cache) do
    Enum.reduce(cache, profile, fn {key, value}, profile ->
      case Map.get(profile, key) do
        nil -> Map.put(profile, key, value)
        _ -> profile
      end
    end)
  end

  # 进程重启后缓存为空：从 cars 表冷启动一次。
  defp seed(nil), do: %{}

  defp seed(id) do
    case TeslaMate.Repo.get(TeslaMate.Log.Car, id) do
      %TeslaMate.Log.Car{} = car ->
        values =
          %{
            model: car.model,
            trim_badging: car.trim_badging,
            marketing_name: car.marketing_name,
            exterior_color: car.exterior_color,
            wheel_type: car.wheel_type,
            spoiler_type: car.spoiler_type
          }
          |> Map.reject(fn {_key, value} -> is_nil(value) end)

        if map_size(values) > 0 do
          :persistent_term.put(key(id), values)
        end

        values

      _ ->
        %{}
    end
  rescue
    _ -> %{}
  end

  defp key(id), do: {__MODULE__, id || :unknown}
end
