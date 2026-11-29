# frozen_string_literal: true

require 'rails_helper'

# Vynucení striktního pořadí u QES šablon (SPEC § 4.6).
RSpec.describe Submission do
  def build_template!(**options)
    account = create(:account)
    user = create(:user, account:)

    create(:template, account:, author: user, **options)
  end

  it 'forces preserved order for a template with a qes field' do
    template = QesHelpers.build_qes_submission(count: 2).template
    submission = create(:submission, template:, account: template.account, submitters_order: 'random')

    expect(submission.reload.submitters_order).to eq('preserved')
  end

  it 'keeps random order for a template without qes fields' do
    template = build_template!
    submission = create(:submission, template:, account: template.account, submitters_order: 'random')

    expect(submission.reload.submitters_order).to eq('random')
  end

  # Snapshot se musí naplnit celý: upstream `SubmitValues` volá
  # `Submissions.update_template_fields!` jen když je `template_fields` prázdné,
  # takže samotné `template_fields` by nechalo `template_schema` nil a dokončení
  # podepisujícího by spadlo na `nil.filter_map` v `GenerateResultAttachments`.
  it 'snapshots the template schema with the fields' do
    template = QesHelpers.build_qes_submission(count: 2).template
    submission = Submissions.create_from_emails(template:, user: template.author,
                                                emails: ['signer@example.com'], source: :invite).first

    expect(submission.template_schema).to eq(template.schema)
    expect(submission.variables_schema).to eq(template.variables_schema)
  end

  # Nález #10: s vypnutým QES platí upstream pořadí, naše `preserved`
  # se nevynucuje.
  it 'keeps random order when QES is disabled' do
    template = QesHelpers.build_qes_submission(count: 2).template
    Qes::Config[:enabled] = false

    submission = create(:submission, template:, account: template.account, submitters_order: 'random')

    expect(submission.reload.submitters_order).to eq('random')
  end
end
