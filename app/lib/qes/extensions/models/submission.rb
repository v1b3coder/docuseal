# frozen_string_literal: true

module Qes
  module Extensions
    module Models
      module Submission
        extend ActiveSupport::Concern

        prepended do
          before_validation :maybe_preserve_qes_order, on: :create
        end

        private

        # QES řetězení podpisů vyžaduje striktní pořadí (SPEC § 4.6).
        # `QES_ENABLED=false` je feature gate (nález #10): s vypnutým QES
        # zůstává upstream pořadí, ne naše vynucené `preserved`.
        def maybe_preserve_qes_order
          return unless Qes.enabled?
          return if template.blank? || template.fields.none? { |field| field['type'] == 'qes' }

          self.submitters_order = :preserved
          # Požadavky QES polí (level, required) se zmrazí při vzniku
          # submissionu (#16); dál se čtou ze snapshotu, ne z šablony.
          #
          # Snapshot se plní celý (jako `Submissions.update_template_fields!`):
          # upstream `SubmitValues` ho doplní jen když je `template_fields`
          # prázdné, takže částečný snapshot by nechal `template_schema` nil
          # (submission z emailové pozvánky ho nenastavuje) a dokončení
          # podepisujícího by spadlo na `nil.filter_map` v
          # `GenerateResultAttachments`.
          self.template_fields ||= template.fields.deep_dup
          self.template_schema ||= template.schema.deep_dup
          self.variables_schema ||= template.variables_schema.deep_dup
        end
      end
    end
  end
end
