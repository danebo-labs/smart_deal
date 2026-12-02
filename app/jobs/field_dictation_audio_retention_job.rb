# frozen_string_literal: true

class FieldDictationAudioRetentionJob < ApplicationJob
  queue_as :default

  retry_on Aws::S3::Errors::ServiceError, Seahorse::Client::NetworkingError, wait: :polynomially_longer, attempts: 8

  def perform(bucket, key)
    return unless key.match?(%r{\A#{FieldCases::DictationAudio::PREFIX}/\d+/\d+/[0-9a-f-]{36}/audio\.(webm|m4a|ogg)\z})

    S3DocumentsService.new(bucket_name: bucket).delete_binary(key)
  end
end
