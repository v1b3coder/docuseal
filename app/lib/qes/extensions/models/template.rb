# frozen_string_literal: true

module Qes
  module Extensions
    module Models
      module Template
        extend ActiveSupport::Concern

        prepended do
          before_validation :ensure_qes_signing_order
          validate :qes_signing_order
        end

        private

        # Pořadí QES šablony je dané polem `submitters` a runtime si ho vynucuje
        # (`Submission#maybe_preserve_qes_order`), ale bez `preserved` v preferencích
        # ho DocuSeal nemusí respektovat (default je `random`). Normalizujeme, místo
        # abychom uložení odmítli: builder posílá jen name/schema/submitters/fields/
        # variables_schema, takže `submitters_order` v UI nastavit nelze a chyba by
        # byla slepá ulička. Explicitní `order` u signerů zůstává plnohodnotná volba.
        def ensure_qes_signing_order
          return unless Qes.enabled? && fields.any? { |field| field['type'] == 'qes' }

          signers = submitters.reject { |submitter| submitter['is_viewer'] }

          return if signers.size <= 1
          return if preferences['submitters_order'] == 'preserved'
          return if signers.all? { |signer| signer['order'].present? }

          self.preferences = preferences.merge('submitters_order' => 'preserved')
        end

        # `QES_ENABLED=false` je feature gate (nález #10): s vypnutým QES se naše
        # validace nespouští, takže operátor může QES šablonu i od-QESovat.
        def qes_signing_order
          return unless Qes.enabled? && fields.any? { |field| field['type'] == 'qes' }

          signers = submitters.reject { |submitter| submitter['is_viewer'] }
          qes_uuids = qes_signer_uuids(signers)

          # QES pole jen u viewera netvoří podpisový řetěz; pořadí nemá co vynucovat.
          return if qes_uuids.empty? || signers.size <= 1

          add_optional_qes_error(signers, qes_uuids)
          return unless order_unique?(signers)

          add_mixed_order_error(signers, qes_uuids)
        end

        def qes_signer_uuids(signers)
          signers.filter_map { |signer| signer['uuid'] if qes_field?(signer) }
        end

        def qes_field?(signer)
          fields.any? { |field| field['submitter_uuid'] == signer['uuid'] && field['type'] == 'qes' }
        end

        # Volitelné QES pole by šlo přeskočit; signer by se stal kresleným
        # až uprostřed digitálního řetězu a další revize by PDF přestavěla.
        def add_optional_qes_error(signers, qes_uuids)
          optional = signers.select do |signer|
            next false unless qes_uuids.include?(signer['uuid'])

            fields.none? { |field| required_qes_field?(field, signer) }
          end

          errors.add(:fields, 'qes_optional_signers_not_allowed') if optional.any?
        end

        def required_qes_field?(field, signer)
          field['submitter_uuid'] == signer['uuid'] && field['type'] == 'qes' && field['required']
        end

        # Chybějící pořadí se nehlásí: `ensure_qes_signing_order` ho normalizuje
        # na `preserved`. Paralelní pořadí (dva signeři se stejným `order`) ale
        # deterministické řetězení neumožňuje ani s `preserved`.
        def order_unique?(signers)
          orders = signer_orders(signers)
          return true if orders.values.uniq.size == orders.size

          errors.add(:fields, 'qes_parallel_signers_not_allowed')
          false
        end

        # Kreslený podpis po digitálním by vyžadoval přestavbu PDF a zrušil
        # předchozí PAdES revizi (SPEC § 4.6); non-QES signeři proto jdou první.
        def add_mixed_order_error(signers, qes_uuids)
          return if qes_uuids.size == signers.size

          orders = signer_orders(signers)
          graphical = signers.reject { |signer| qes_uuids.include?(signer['uuid']) }
          return if graphical.map { |signer| orders[signer['uuid']] }.max <
                    qes_uuids.map { |uuid| orders[uuid] }.min

          errors.add(:fields, 'qes_signers_must_be_last')
        end

        def signer_orders(signers)
          signers.each_with_index.to_h do |signer, index|
            [signer['uuid'], (signer['order'].presence || index).to_i]
          end
        end
      end
    end
  end
end
