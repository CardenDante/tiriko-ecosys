defmodule Tiriko.Phone do
  @moduledoc "Kenyan phone number helpers. Canonical form is 2547XXXXXXXX / 2541XXXXXXXX."

  def normalize(nil), do: nil

  def normalize(phone) do
    digits = String.replace(phone, ~r/\D/, "")

    cond do
      String.starts_with?(digits, "254") -> digits
      String.starts_with?(digits, "0") and byte_size(digits) == 10 -> "254" <> binary_part(digits, 1, 9)
      byte_size(digits) == 9 -> "254" <> digits
      true -> digits
    end
  end
end
