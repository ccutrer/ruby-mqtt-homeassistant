# frozen_string_literal: true

require "mqtt"
require "mqtt-homeassistant"

RSpec.describe MQTT::HomeAssistant::Client do
  let(:client) { MQTT::Client.new }
  let(:publications) { [] }

  before do
    allow(client).to receive(:publish) do |topic, payload, retain:, qos:|
      publications << [topic, payload, retain, qos]
    end
  end

  it "abbreviates standalone component payloads without mutating caller metadata" do
    device = { identifiers: ["bridge"], manufacturer: "Example" }.freeze
    client.publish_hass_sensor("temperature", state_topic: "bridge/temperature", device:)

    topic, payload, retain, qos = publications.fetch(0)
    expect([topic, retain, qos]).to eq(["homeassistant/sensor/temperature/config", true, 1])
    expect(JSON.parse(payload)).to eq(
      "stat_t" => "bridge/temperature",
      "dev" => { "ids" => ["bridge"], "mf" => "Example" }
    )
  end

  it "marks legacy topics before publishing device discovery and clears them afterward" do
    client.publish_hass_device("bridge",
                               discovery_prefix: "discovery",
                               migrate_discovery: true,
                               device: { identifiers: ["bridge"], name: "Bridge" },
                               origin: { name: "Example" }) do
      client.publish_hass_sensor("temperature", state_topic: "bridge/temperature", unique_id: "bridge_temperature")
      client.publish_hass_button("reset", command_topic: "bridge/reset", unique_id: "bridge_reset")
    end

    sensor_topic = "discovery/sensor/bridge/temperature/config"
    button_topic = "discovery/button/bridge/reset/config"
    device_topic = "discovery/device/bridge/config"
    expect(publications.map(&:first)).to eq([sensor_topic, button_topic, device_topic, sensor_topic, button_topic])
    expect(publications.map { |_, _, retain, qos| [retain, qos] }).to all(eq([true, 1]))

    expected_config = {
      "dev" => { "ids" => ["bridge"], "name" => "Bridge" },
      "o" => { "name" => "Example" },
      "cmps" => {
        "temperature" => { "p" => "sensor", "stat_t" => "bridge/temperature", "uniq_id" => "bridge_temperature" },
        "reset" => { "p" => "button", "cmd_t" => "bridge/reset", "uniq_id" => "bridge_reset" }
      }
    }
    first_marker, second_marker, config, first_cleanup, second_cleanup = publications.map { |entry| entry[1] }
    expect([first_marker, second_marker].map { |payload| JSON.parse(payload) }).to all(eq("migrate_discovery" => true))
    expect(JSON.parse(config)).to eq(expected_config)
    expect([first_cleanup, second_cleanup]).to all(eq(""))
  end
end
