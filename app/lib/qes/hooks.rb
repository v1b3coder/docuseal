# frozen_string_literal: true

module Qes
  # Explicitní hooky do upstream metod. `nil` znamená "pokračuj upstreamem";
  # non-nil znamená "nahraď výsledek". Nikdy nekopírují tělo upstream metody.
  module Hooks
    module_function

    def pdf_signatures(io, trusted_certs)
      return unless Qes.enabled?

      io.binmode if io.respond_to?(:binmode)
      io.rewind
      Qes::PdfiumTrust.report(io, trusted_certs)
    end

    def audit_page(composer, submission)
      return unless Qes.active_for?(submission)

      Qes::AuditPage.append(composer, submission)
    end

    def finalize_values(submitter, required_field_uuids_acc: Set.new)
      return unless Qes.active_for?(submitter.submission)

      Qes::SigningValues.finalize!(submitter, required_field_uuids_acc:)

      submitter
    end

    # Pozvánka dalšího signera v `preserved` řetězu (SPEC § 4.6). Upstream bere
    # `sent_at` jako "ještě nebyl pozván", ale e-mail může odejít dřív, než je
    # signer na řadě (ruční Send email, API `submitters_order: random`); pozvánka
    # po dokončení předchůdce se pak tiše zahodí. Pro QES ptáme, jestli byl
    # pozván od dokončení předchůdce, ne jestli mu někdy něco odešlo.
    def invitation_pending?(submitter)
      return submitter.sent_at.blank? unless Qes.active_for?(submitter.submission)
      return true if submitter.sent_at.blank?

      previous_completed_at = submitter.submission.submitters.where.not(id: submitter.id).maximum(:completed_at)

      previous_completed_at.present? &&
        !submitter.submission_events
                 .where(event_type: 'send_email')
                 .where('created_at >= ?', previous_completed_at)
                 .exists?
    end
  end
end
