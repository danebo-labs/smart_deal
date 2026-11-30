# frozen_string_literal: true

module FieldDictationSttHelper
  def with_field_stt(client)
    configured = SpeechToText::Client.method(:configured?)
    factory = SpeechToText::Client.method(:for)
    SpeechToText::Client.define_singleton_method(:configured?) { |provider| provider == "groq" && client.present? }
    SpeechToText::Client.define_singleton_method(:for) do |provider|
      raise "Unexpected STT provider #{provider}" unless provider == "groq" && client

      client
    end
    yield
  ensure
    SpeechToText::Client.define_singleton_method(:configured?, configured)
    SpeechToText::Client.define_singleton_method(:for, factory)
  end
end
