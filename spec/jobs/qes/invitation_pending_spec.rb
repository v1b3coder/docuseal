# frozen_string_literal: true

require 'rails_helper'

# Pozvánka dalšího signera v `preserved` řetězu (SPEC § 4.6). Upstream se ptá
# na `sent_at` ("nikdy mu neodešel e-mail"), jenže e-mail může odejít dřív, než
# je signer na řadě (ruční Send email, API `submitters_order: random`) — a pak
# se pozvánka po dokončení předchůdce tiše zahodí.
RSpec.describe ProcessSubmitterCompletionJob do
  let(:account) { create(:account) }
  let(:user) { create(:user, account:) }
  let(:template) do
    template = without_page_previews do
      create(:template, account:, author: user, submitter_count: 2, only_field_types: %w[text])
    end

    template.fields += [{
      'uuid' => SecureRandom.uuid,
      'submitter_uuid' => template.submitters.last['uuid'],
      'name' => 'QES signature',
      'type' => 'qes',
      'required' => true,
      'preferences' => { 'level' => 'ades' },
      'areas' => [{ 'x' => 0.1, 'y' => 0.7, 'w' => 0.3, 'h' => 0.06,
                    'attachment_uuid' => template.schema.first['attachment_uuid'], 'page' => 0 }]
    }]
    template.preferences = template.preferences.merge('submitters_order' => 'preserved')
    template.save!

    template
  end
  let(:submission) { create(:submission, template:, account:, submitters_order: 'preserved') }
  let!(:first_signer) { create(:submitter, submission:, uuid: template.submitters.first['uuid']) }
  let!(:next_signer) { create(:submitter, submission:, uuid: template.submitters.last['uuid']) }

  before do
    create(:encrypted_config, key: EncryptedConfig::ESIGN_CERTS_KEY,
                              value: GenerateCertificate.call.transform_values(&:to_pem))
  end

  def invited_submitter_ids
    SendSubmitterInvitationEmailJob.jobs.map { |job| job['args'].first['submitter_id'] }
  end

  def complete_first_signer!
    described_class.new.perform('submitter_id' => first_signer.id, 'is_last' => false)
  end

  it 'invites the next signer after the previous one completes' do
    first_signer.update!(completed_at: Time.current)

    complete_first_signer!

    expect(invited_submitter_ids).to include(next_signer.id)
  end

  it 'invites the next signer even when an email went out before their turn' do
    first_signer.update!(completed_at: Time.current)
    first_signer.update_column(:sent_at, 1.hour.ago)
    next_signer.update_column(:sent_at, 1.hour.ago)

    complete_first_signer!

    expect(invited_submitter_ids).to include(next_signer.id)
  end

  it 'does not invite twice when the invitation already went out after the completion' do
    first_signer.update!(completed_at: 1.hour.ago)
    next_signer.update_column(:sent_at, 30.minutes.ago)

    SubmissionEvent.create!(submitter: next_signer, event_type: 'send_email')

    complete_first_signer!

    expect(invited_submitter_ids).to be_empty
  end

  it 'keeps upstream behaviour when QES is disabled' do
    Qes::Config[:enabled] = false

    first_signer.update!(completed_at: Time.current)
    next_signer.update_column(:sent_at, 1.hour.ago)

    complete_first_signer!

    expect(invited_submitter_ids).to be_empty
  end
end
