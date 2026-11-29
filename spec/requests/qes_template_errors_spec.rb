# frozen_string_literal: true

require 'rails_helper'

# Regrese R4 z docs/22-final-audit-fork.md: neplatná QES šablona musí vrátit
# 422 s textem, ne 500 a tiché neuložení v builderu.
RSpec.describe 'QES template validation errors', type: :request do
  let(:submission) { QesHelpers.build_qes_submission(count: 2) }
  let(:template) { submission.template }
  let(:author) { template.author }

  before do
    QesHelpers.configure!
    sign_in(author)
  end

  def fields_without_qes_for(submitter)
    template.fields.reject do |field|
      field['type'] == 'qes' && field['submitter_uuid'] == submitter['uuid']
    end
  end

  it 'returns 422 when a graphical signer is ordered after a QES signer' do
    put template_path(template), params: {
      template: { fields: fields_without_qes_for(template.submitters.last), submitters: template.submitters }
    }, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to include(I18n.t('qes.error.qes_signers_must_be_last'))
    expect(template.reload.fields.count { |field| field['type'] == 'qes' }).to eq(2)
  end

  it 'saves a template with a graphical signer before a QES signer' do
    put template_path(template), params: {
      template: { fields: fields_without_qes_for(template.submitters.first), submitters: template.submitters }
    }, as: :json

    expect(response).to have_http_status(:ok)
    expect(template.reload.fields.count { |field| field['type'] == 'qes' }).to eq(1)
  end

  it 'returns 422 from the templates API instead of 500' do
    put "/api/templates/#{template.id}",
        headers: { 'x-auth-token' => author.access_token.token },
        params: { fields: fields_without_qes_for(template.submitters.last), submitters: template.submitters }.to_json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to include(I18n.t('qes.error.qes_signers_must_be_last'))
  end

  # Builder posílá JSON body bez `Accept: application/json` (fetch default `*/*`),
  # takže se chyba musí poznat podle těla requestu, ne podle `request.format`.
  it 'returns 422 for the builder autosave with fetch headers' do
    put template_path(template),
        params: { template: { fields: fields_without_qes_for(template.submitters.last),
                              submitters: template.submitters } }.to_json,
        headers: { 'Accept' => '*/*', 'Content-Type' => 'application/json' }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to include(I18n.t('qes.error.qes_signers_must_be_last'))
  end

  it 'renders the preferences modal with the error instead of 500' do
    # Starší šablona s volitelným QES polem: nová pravidla ji odmítnou při každém uložení.
    Qes::Config[:enabled] = false
    template.update!(fields: template.fields.map { |field| field.merge('required' => false) })
    Qes::Config[:enabled] = true

    post template_preferences_path(template), params: { template: { preferences: { require_phone_2fa: true } } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(I18n.t('qes.error.qes_optional_signers_not_allowed'))
  end

  # Nález #5: hook nesmí převést RecordInvalid z jiného záznamu na QES 422.
  it 're-raises RecordInvalid from a record other than the template' do
    template # materializovat před stubem, helper sám volá save!

    allow_any_instance_of(Template).to receive(:save!)
      .and_raise(ActiveRecord::RecordInvalid.new(Submitter.new))

    expect do
      post template_preferences_path(template), params: { template: { preferences: { submitters_order: '' } } }
    end.to raise_error(ActiveRecord::RecordInvalid)
  end

  # Nález #10: s vypnutým QES se naše validace nespouští, takže úprava
  # šablony nesmí skončit 500 (`TemplateErrors` výjimku znovu vyhodí).
  it 'saves the template when QES is disabled instead of returning 500' do
    Qes::Config[:enabled] = false

    put template_path(template), params: {
      template: { fields: fields_without_qes_for(template.submitters.last), submitters: template.submitters }
    }, as: :json

    expect(response).to have_http_status(:ok)
  end
end
