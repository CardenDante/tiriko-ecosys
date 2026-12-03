defmodule TirikoWeb.PageControllerTest do
  use TirikoWeb.ConnCase

  test "GET / shows the public site", %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)
    assert html =~ "Our services"
    assert html =~ "/users/log-in"
    refute html =~ "phoenixframework"
  end
end
