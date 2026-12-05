defmodule HimaApi.Probe do
  @moduledoc """
  只读诊断探针：观察 HIMA 云端快照的实际更新频率。

  用于回答“轮询 2.5 秒，为什么位置还是稀疏”这类问题。它不会写数据库，
  也不会启动常驻进程；由人工在行驶时通过 release RPC 调用，例如：

      HimaApi.Probe.run(120)

  每个采样点只输出时间戳、速度、里程和相对上一点的位移，不输出车牌、
  VIN、token 或绝对经纬度。
  """

  alias HimaApi.Omp

  @default_seconds 120
  @default_interval_ms 1_000

  @doc """
  以 `interval_ms` 为间隔采样 `seconds` 秒。

  返回采样条数；出错时返回 `{:error, reason}`。
  """
  def run(seconds \\ @default_seconds, interval_ms \\ @default_interval_ms) do
    with {:ok, bundle, vehicle_id} <- auth() do
      deadline = System.monotonic_time(:millisecond) + seconds * 1_000
      loop(bundle, vehicle_id, deadline, interval_ms, nil, 0)
    else
      {:error, reason} ->
        IO.puts("HIMA probe: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc "从 dynamic-infos 响应中提取诊断字段。"
  def sample(dynamic) when is_map(dynamic) do
    loc = dynamic["location"] || %{}
    position = loc["location"] || %{}
    vs = dynamic["vehicleStatus"] || %{}

    %{
      top: ms(dynamic["lastUpdatedAt"]),
      loc: ms(loc["lastUpdatedAt"]),
      gps: ms(loc["gpsTime"]),
      vs: ms(vs["lastUpdatedAt"]),
      lat: number(position["latitude"]),
      lon: number(position["longitude"]),
      speed: number(vs["speed"]),
      odometer: number(vs["totalMileage"]),
      gear: vs["gearSignal"],
      gps_valid: position["validFlag"]
    }
  end

  def sample(_), do: %{}

  defp loop(bundle, vehicle_id, deadline, interval_ms, previous, count) do
    case Omp.dynamic_infos(bundle, vehicle_id) do
      {:ok, dynamic} ->
        current = sample(dynamic)
        print(current, previous)
        count = count + 1

        if System.monotonic_time(:millisecond) + interval_ms >= deadline do
          IO.puts("HIMA probe: #{count} samples")
          {:ok, count}
        else
          Process.sleep(interval_ms)
          loop(bundle, vehicle_id, deadline, interval_ms, current, count)
        end

      {:error, reason} ->
        IO.puts("HIMA probe error: #{inspect(reason)}")

        if System.monotonic_time(:millisecond) + interval_ms >= deadline do
          IO.puts("HIMA probe: #{count} samples (last error)")
          {:ok, count}
        else
          Process.sleep(interval_ms)
          loop(bundle, vehicle_id, deadline, interval_ms, previous, count)
        end
    end
  end

  defp print(current, previous) do
    moved =
      case previous do
        %{lat: lat, lon: lon} when is_number(lat) and is_number(lon) ->
          case {current.lat, current.lon} do
            {lat2, lon2} when is_number(lat2) and is_number(lon2) ->
              distance_m(lat, lon, lat2, lon2) |> Float.round(1)

            _ ->
              nil
          end

        _ ->
          nil
      end

    IO.puts(
      "HIMA probe " <>
        "top=#{timestamp(current.top)} " <>
        "loc=#{timestamp(current.loc)} " <>
        "gps=#{timestamp(current.gps)} " <>
        "vs=#{timestamp(current.vs)} " <>
        "speed=#{current.speed} " <>
        "odo=#{current.odometer} " <>
        "gear=#{current.gear} " <>
        "valid=#{current.gps_valid} " <>
        "moved_m=#{moved}"
    )
  end

  defp auth do
    case :ets.lookup(TeslaMate.Api, :auth) do
      [auth: %TeslaApi.Auth{token: raw}] ->
        with {:ok, bundle} <- HimaApi.Auth.parse_bundle(raw),
             id when is_integer(id) <- vehicle_id(bundle) do
          {:ok, bundle, id}
        else
          _ -> {:error, :invalid_auth_bundle}
        end

      _ ->
        {:error, :not_signed_in}
    end
  end

  defp vehicle_id(bundle) do
    case bundle["vehicleId"] || bundle["vehicleIdStr"] do
      id when is_integer(id) ->
        id

      id when is_binary(id) ->
        case Integer.parse(id) do
          {id, _} -> id
          _ -> nil
        end

      id when is_float(id) ->
        trunc(id)

      _ ->
        nil
    end
  end

  defp ms(value) do
    case number(value) do
      value when is_number(value) and value > 10_000_000_000 -> trunc(value)
      value when is_number(value) and value > 1_000_000_000 -> trunc(value * 1000)
      _ -> nil
    end
  end

  defp timestamp(nil), do: "-"

  defp timestamp(ms) do
    ms
    |> DateTime.from_unix!(:millisecond)
    |> DateTime.to_iso8601()
  end

  defp number(value) when is_number(value), do: value

  defp number(value) when is_binary(value) do
    case Float.parse(value) do
      {number, _} -> number
      :error -> nil
    end
  end

  defp number(_), do: nil

  # 近似球面距离，单位米；只用于诊断日志。
  defp distance_m(lat1, lon1, lat2, lon2) do
    rlat1 = lat1 * :math.pi() / 180
    rlat2 = lat2 * :math.pi() / 180
    dlat = rlat2 - rlat1
    dlon = (lon2 - lon1) * :math.pi() / 180

    a =
      :math.sin(dlat / 2) * :math.sin(dlat / 2) +
        :math.cos(rlat1) * :math.cos(rlat2) * :math.sin(dlon / 2) * :math.sin(dlon / 2)

    2 * 6_371_000 * :math.atan2(:math.sqrt(a), :math.sqrt(1 - a))
  end
end
