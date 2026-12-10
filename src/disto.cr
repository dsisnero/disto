require "./disto/protocol"
require "./disto/format"
require "./disto/transport"
require "./disto/device_dump"
require "./disto/client"
require "./disto/auto"
require "./disto/commands"
require "./disto/web"
require "./disto/hid"

{% if flag?(:linux) %}
  require "./disto/transport/bluez"
{% end %}

{% if flag?(:btleplug) %}
  require "./disto/transport/btleplug"
{% end %}

# Crystal client for Leica DISTO laser distance meters.
#
# `Disto::Protocol` is pure and hardware-independent; `Disto::Transport`
# supplies the BLE stack; `Disto::Client` ties them together.
module Disto
  VERSION = "0.1.0"
end
