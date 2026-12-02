defmodule TirikoWeb.Admin.Helpers do
  @moduledoc "Formatting and small UI pieces shared by back-office pages."
  use Phoenix.Component

  def kes(nil), do: "KES 0"
  def kes(%Decimal{} = d), do: "KES " <> group(d |> Decimal.round(0) |> Decimal.to_string(:normal))
  def kes(n), do: kes(Decimal.new("#{n}"))

  def litres(nil), do: "—"
  def litres(%Decimal{} = d) do
    if Decimal.gt?(Decimal.abs(d), 10_000),
      do: "#{d |> Decimal.div(1000) |> Decimal.round(1) |> Decimal.to_string(:normal)} m³",
      else: "#{group(d |> Decimal.round(0) |> Decimal.to_string(:normal))} L"
  end

  def pct(nil), do: "—"
  def pct(d), do: "#{d}%"

  def dt(nil), do: "—"
  def dt(%DateTime{} = t), do: t |> DateTime.add(3 * 3600) |> Calendar.strftime("%d %b %Y %H:%M")
  def dt(%NaiveDateTime{} = t), do: Calendar.strftime(t, "%d %b %Y %H:%M")
  def date(nil), do: "—"
  def date(d), do: Calendar.strftime(d, "%d %b %Y")

  defp group(str) do
    {sign, digits} = if String.starts_with?(str, "-"), do: {"-", String.trim_leading(str, "-")}, else: {"", str}

    grouped =
      digits |> String.reverse() |> String.graphemes() |> Enum.chunk_every(3) |> Enum.map(&Enum.join/1)
      |> Enum.join(",") |> String.reverse()

    sign <> grouped
  end

  attr :label, :string, required: true
  attr :value, :string, required: true
  attr :hint, :string, default: nil
  attr :tone, :string, default: "default"

  def stat(assigns) do
    ~H"""
    <div class="bg-white rounded-lg border border-base-300 px-5 py-4">
      <div class="text-xs uppercase tracking-wide text-secondary/60">{@label}</div>
      <div class={["text-2xl font-semibold mt-1 tabular-nums", @tone == "bad" && "text-error", @tone == "good" && "text-primary"]}>
        {@value}
      </div>
      <div :if={@hint} class="text-xs text-secondary/60 mt-1">{@hint}</div>
    </div>
    """
  end

  attr :status, :string, required: true

  def badge(assigns) do
    ~H"""
    <span class={[
      "badge badge-sm",
      @status in ~w(paid matched confirmed resolved open_valve online completed open) && "badge-success",
      @status in ~w(unpaid unmatched failed critical closed offline) && "badge-error",
      @status in ~w(partial pending sent acknowledged warning dispensing) && "badge-warning"
    ]}>
      {@status}
    </span>
    """
  end

  attr :title, :string, required: true
  slot :actions
  slot :inner_block

  def page_header(assigns) do
    ~H"""
    <div class="flex items-end justify-between mb-6 gap-4">
      <div>
        <h1 class="text-2xl font-semibold text-secondary">{@title}</h1>
        <p :if={@inner_block != []} class="text-sm text-secondary/60 mt-1">{render_slot(@inner_block)}</p>
      </div>
      <div class="flex gap-2">{render_slot(@actions)}</div>
    </div>
    """
  end

  slot :inner_block, required: true
  attr :title, :string, required: true
  attr :back, :string, required: true

  def form_panel(assigns) do
    ~H"""
    <div class="bg-white rounded-lg border border-base-300 p-6 mb-6 max-w-2xl">
      <div class="flex justify-between items-center mb-4">
        <h2 class="font-semibold text-secondary">{@title}</h2>
        <.link patch={@back} class="text-sm link">Close</.link>
      </div>
      {render_slot(@inner_block)}
    </div>
    """
  end

  def options(list, label_fun \\ & &1.name), do: Enum.map(list, &{label_fun.(&1), &1.id})
end
