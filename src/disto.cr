require "./disto/protocol"
require "./disto/format"
require "./disto/transport"
require "./disto/device_dump"
require "./disto/profile"
require "./disto/reading"
require "./disto/session"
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
# Three layers, from bottom to top:
#
# * `Disto::Protocol` - pure UUIDs, packet layouts and decoding; no Bluetooth.
# * `Disto::Transport` - one BLE stack per platform (`BlueZ`, `Btleplug`).
# * `Disto::Session` - the public API. It picks the transport, resolves the
#   device dialect (`Disto::Profile`), normalizes measurements into
#   `Disto::Reading`, and hides MAC-vs-UUID identifiers, D-vs-X command sets
#   and CRLF rules.
#
# `Disto::Client` and `Disto::Auto` remain available as the raw event-level
# layers used by the diagnostic CLI commands.
module Disto
  VERSION = "0.1.0"

  # Connect to a DISTO without knowing the platform, the transport, the
  # identifier format or the device dialect.
  #
  # ```
  # Disto.open.tap do |disto|
  #   puts disto.model   # => "X4-1"
  #   puts disto.measure # => 0.694 m · tilt -0.51°
  #   disto.close
  # end
  # ```
  def self.open(id : String? = nil, transport : Transport? = nil,
                family : Profile::Family? = nil,
                timeout : Time::Span = 30.seconds,
                scan_timeout : Time::Span = 10.seconds) : Session
    Session.open(id, transport, family, timeout, scan_timeout)
  end

  # Connect, yield the session, and always release the device afterwards.
  #
  # ```
  # Disto.open do |disto|
  #   puts disto.model
  #   puts disto.measure.format
  # end
  # ```
  def self.open(id : String? = nil, transport : Transport? = nil,
                family : Profile::Family? = nil,
                timeout : Time::Span = 30.seconds,
                scan_timeout : Time::Span = 10.seconds,
                & : Session ->) : Nil
    Session.open(id, transport, family, timeout, scan_timeout) { |session| yield session }
  end

  # Connect, take one measurement, release. The one-liner form of
  # `Disto.open(...) { |disto| disto.measure }`.
  def self.measure(id : String? = nil, timeout : Time::Span = 30.seconds) : Reading
    session = open(id, timeout: timeout)
    begin
      session.measure
    ensure
      session.release
    end
  end
end
