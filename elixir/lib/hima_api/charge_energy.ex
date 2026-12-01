defmodule HimaApi.ChargeEnergy do
  @moduledoc """
  充电电量（电池侧）估算。

  HIMA `dynamic-infos` 没有累计充电电量字段，但提供实时充电功率。
  这里在充电会话内按时间积分 `charger_power`，得到累计
  `charge_energy_added`，写入 `TeslaApi.Vehicle.State.Charge`；
  TeslaMate 现有的 `charges` / `charging_processes` 统计无需修改。

  不用“续航增量 × 平均能耗”的原因：平均能耗是行车能耗，充电时
  续航增长与电池实际输入能量并不等价，容易高估（曾出现 added
  大于 used）。按功率积分与 TeslaMate 计算 `charge_energy_used`
  使用同一组电压/电流/功率数据，量级一致。

  状态保存在 `:persistent_term`（每辆车一个 key），不引入额外进程。
  估算只在充电会话期间使用；断开后清除，下一次充电重新取基线。
  """

  @charging_states ~w(Starting Charging)
  @finished_states ~w(Complete Stopped)
  @ms_per_hour 3_600_000

  @doc """
  返回当前充电会话累计估算电量（kWh）。

  `power` 是 `HimaApi.State` 计算出的充电功率（kW），可以为 nil。
  `timestamp` 是 HIMA 快照时间（毫秒）。
  """
  def estimate(vehicle_id, power, charging_state, timestamp) do
    key = key(vehicle_id)
    state = :persistent_term.get(key, nil)

    cond do
      charging_state == nil ->
        energy(state)

      charging_state == "Disconnected" ->
        reset(key)
        nil

      charging_state in @charging_states ->
        charging_iteration(key, state, power, timestamp)

      charging_state in @finished_states ->
        finish_iteration(key, state, timestamp)

      true ->
        energy(state)
    end
  end

  defp charging_iteration(key, state, power, timestamp) do
    stale? = !!(state && state.last_ts && timestamp && timestamp < state.last_ts)
    same? = !!(state && state.last_ts && timestamp && timestamp == state.last_ts)

    cond do
      stale? or same? ->
        energy(state)

      state && state.phase == :charging ->
        state = advance(state, power, timestamp)
        :persistent_term.put(key, state)
        energy(state)

      true ->
        # 新充电会话（或上一会话已结束）：从 0 开始，避免把
        # Complete 之后的无充电时间积分进新会话。
        state = %{phase: :charging, last_energy: 0.0, last_ts: timestamp}
        :persistent_term.put(key, state)
        energy(state)
    end
  end

  defp finish_iteration(_key, nil, _timestamp), do: nil

  defp finish_iteration(key, state, timestamp) do
    stale? = !!(state.last_ts && timestamp && timestamp < state.last_ts)
    same? = !!(state.last_ts && timestamp && timestamp == state.last_ts)

    if stale? or same? do
      energy(state)
    else
      state = %{state | phase: :finished, last_ts: timestamp || state.last_ts}
      :persistent_term.put(key, state)
      energy(state)
    end
  end

  defp advance(state, power, timestamp) do
    last_energy =
      if is_number(power) and power > 0 and is_number(state.last_ts) and is_number(timestamp) and
           timestamp > state.last_ts do
        state.last_energy + power * (timestamp - state.last_ts) / @ms_per_hour
      else
        state.last_energy
      end

    %{
      state
      | phase: :charging,
        last_energy: last_energy,
        last_ts: timestamp || state.last_ts
    }
  end

  defp energy(%{phase: phase, last_energy: energy})
       when phase in [:charging, :finished] and is_number(energy),
       do: Float.round(energy, 3)

  defp energy(_), do: nil

  defp reset(key), do: :persistent_term.erase(key)

  defp key(vehicle_id), do: {__MODULE__, vehicle_id || :unknown}
end
