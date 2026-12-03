defmodule TirikoWeb.PageHTML do
  @moduledoc "The public site."
  use TirikoWeb, :html

  embed_templates "page_html/*"

  def pay_steps(paybill) do
    business =
      if paybill in [nil, ""],
        do: "Enter our Paybill business number.",
        else: "Enter business number #{paybill}."

    [
      "Open M-Pesa and choose Lipa na M-Pesa, then Pay Bill.",
      business,
      "For the account number, enter your building account number (it is on your bill).",
      "Enter the amount and your PIN. Your receipt arrives by SMS."
    ]
  end
end
